#!/usr/bin/env bash
# But: éprouver sur le poste, sans AWS, la sauvegarde et la restauration de session de la production
# (deploy/terraform/aws/files/microcrm.sh), avec la vraie application et un vrai PostgreSQL.
# Fonctionnement: lance la version publiée en configuration de production, saisit une donnée, sauvegarde, détruit la
# base, repart de zéro, restaure et retrouve la donnée. La commande `aws` est remplacée : les « objets S3 » sont des
# fichiers d'un dossier temporaire. Ne prouve ni les droits S3, ni l'expiration, ni la recréation de la machine.
# Usage: scripts/essais/essai_sauvegarde.sh [version]      (défaut : la version « Latest » des releases)
# Paramètres: HTTPS_PORT (défaut 4543), HTTP_PORT (défaut 4580). Prérequis : Docker, gh connecté, curl, openssl.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
version=${1:-$(gh release view --json tagName --jq .tagName)}
https_port=${HTTPS_PORT:-4543}
url="https://localhost:$https_port"
work=$(mktemp -d)
project=microcrm-essai-sauvegarde
fail() { echo "ÉCHEC: $*" >&2; exit 1; }

mkdir -p "$work/app/env" "$work/app/secrets" "$work/etc" "$work/seau" "$work/bin"
cp "$root"/deploy/compose/compose.yaml "$root"/deploy/compose/compose.hardened.yaml "$work/app/"
printf 'PUBLIC_URL=%s\nSITE_ADDRESS=localhost\nBIND_ADDRESS=127.0.0.1\nHTTP_PORT=%s\nHTTPS_PORT=%s\n' \
  "$url" "${HTTP_PORT:-4580}" "$https_port" >"$work/app/env/production.env"
chmod 700 "$work/app/secrets"
(umask 022 && openssl rand -hex 24 >"$work/app/secrets/db_password")

prefix="ghcr.io/$(gh repo view --json nameWithOwner --jq '.nameWithOwner | ascii_downcase')/"
digests=$(gh release download "$version" --pattern images-digests.env -O -)
printf 'FRONT_IMAGE=%smicrocrm-front@%s\nBACK_IMAGE=%smicrocrm-back@%s\n' \
  "$prefix" "$(sed -n 's/^front=//p' <<<"$digests")" "$prefix" "$(sed -n 's/^back=//p' <<<"$digests")" >"$work/etc/images.env"
printf 'BUCKET=essai\nIMAGE_PREFIX=%s\n' "$prefix" >"$work/etc/config"

cat >"$work/bin/aws" <<'FAUX'
#!/usr/bin/env bash
bucket=$FAKE_BUCKET
path() { echo "$bucket/${1#s3://essai/}"; }
case "$1 $2" in
  "s3 cp")
    args=(); for a in "${@:3}"; do [[ $a == --* || $a == AES256 ]] || args+=("$a"); done
    src=${args[0]} dst=${args[1]}
    [[ $src == s3://* ]] && src=$(path "$src")
    [[ $dst == s3://* ]] && { dst=$(path "$dst"); mkdir -p "$(dirname "$dst")"; }
    cp "$src" "$dst" ;;
  "s3api list-objects-v2") keys=$(cd "$bucket" && find . -type f | sed 's|^\./||' | tr '\n' '\t'); echo "${keys:-None}" ;;
  *) exit 1 ;;
esac
FAUX
chmod 755 "$work/bin/aws"

compose() {
  docker compose -p "$project" --env-file "$work/app/env/production.env" --env-file "$work/etc/images.env" \
    -f "$work/app/compose.yaml" -f "$work/app/compose.hardened.yaml" "$@"
}
tool() {
  PATH="$work/bin:$PATH" FAKE_BUCKET="$work/seau" MICROCRM_ETC="$work/etc" MICROCRM_APP="$work/app" \
    MICROCRM_PROJECT="$project" bash "$root/deploy/terraform/aws/files/microcrm.sh" "$@"
}
cleanup() { compose down -v >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
up() { compose up -d --no-build --wait --wait-timeout 300 >/dev/null; }
# Certificat de l'autorité interne de Caddy, sur la boucle locale : le valider n'apporterait rien ici.
call() { curl --silent --show-error --fail --insecure "$@"; } # NOSONAR : raison ci-dessus

echo "== Session 1, version $version : première session, donnée saisie, sauvegarde"
up
tool restore-session
marker="essai-$(date +%s)@example.net"
call -H "Origin: $url" -H 'Content-Type: application/json' \
  -d "{\"firstName\":\"Essai\",\"lastName\":\"Sauvegarde\",\"email\":\"$marker\"}" "$url/api/persons" >/dev/null
tool save-session

echo "== La machine disparaît : base et volumes détruits"
compose down -v >/dev/null

echo "== Session 2 : machine neuve, restauration"
up
call "$url/api/persons?size=1000" | grep -qF "$marker" && fail "la base neuve contient déjà la donnée : essai sans valeur"
# Table ajoutée comme par une version plus récente que la sauvegarde : la restauration doit la retirer.
compose exec -T db psql -U microcrm -d microcrm --quiet -c 'CREATE TABLE version_plus_recente (id int)' </dev/null
tool restore-session
call "$url/api/persons?size=1000" | grep -qF "$marker" || fail "donnée perdue après la restauration"
tables=$(compose exec -T db psql -U microcrm -d microcrm -At -c "SELECT to_regclass('version_plus_recente')" </dev/null)
[[ -z "$tables" ]] || fail "la table plus récente est restée : $tables"
echo "== Session 3 : la sauvegarde d'une base restaurée se restaure à son tour"
tool save-session
compose down -v >/dev/null
up
tool restore-session
call "$url/api/persons?size=1000" | grep -qF "$marker" || fail "donnée perdue à la deuxième restauration"
echo "Réussi : la donnée saisie en session 1 est retrouvée en session 3."
