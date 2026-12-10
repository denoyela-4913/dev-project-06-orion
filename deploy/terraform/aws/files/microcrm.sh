#!/usr/bin/env bash
# But: exploiter MicroCRM sur l'instance AWS. Installé sous /usr/local/bin/microcrm par Ansible (rôle microcrm).
# Usage (en root sur l'instance, par Session Manager) :
#   microcrm status
#   microcrm backup                        sauvegarde de la base (pg_dump) vers S3, sans arrêter le back
#   microcrm list                          sauvegardes disponibles
#   CONFIRM=oui microcrm restore <nom>     remplace les données actuelles par la sauvegarde
#   microcrm save-session                  sauvegarde, puis copie sessions/derniere.dump relue dans S3 (avant destruction)
#   microcrm restore-session               reprend cette copie ; base vide seulement si le seau n'a jamais servi
#   microcrm check-expiry                  alerte si l'échéance de la session (sessions/echeance) est passée
#   microcrm deploy <empreinte front> <empreinte back>
#                                          sauvegarde, nouvelle version, retour à la précédente si elle échoue
# Réglages : /etc/microcrm/config (BUCKET, IMAGE_PREFIX, ALERT_TOPIC) et images.env, écrits à l'installation.
# Paramètres: MICROCRM_ETC (dossier des réglages, défaut /etc/microcrm), MICROCRM_APP (fichiers Compose, défaut
# /opt/microcrm/deploy/compose), MICROCRM_PROJECT (défaut microcrm-production).
set -euo pipefail

etc=${MICROCRM_ETC:-/etc/microcrm}
app=${MICROCRM_APP:-/opt/microcrm/deploy/compose}
project=${MICROCRM_PROJECT:-microcrm-production}
# shellcheck source=/dev/null
. "$etc/config"

usage() { echo "Usage: $0 <status|backup|list|restore <nom>|save-session|restore-session|check-expiry|deploy <front> <back>>" >&2; exit 2; }
# Hors des préfixes que le seau fait expirer : la copie de session doit survivre à une longue pause.
last_session=sessions/derniere.dump

compose() {
  docker compose -p "$project" --env-file "$app/env/production.env" --env-file "$etc/images.env" \
    -f "$app/compose.yaml" -f "$app/compose.hardened.yaml" "$@"
}

up() { compose up -d --no-build --wait --wait-timeout 240; }

# La base est un PostgreSQL séparé (service `db` de compose.hardened.yaml). Sauvegarde et restauration passent par lui:
# `pg_dump` (format personnalisé) donne une copie cohérente sans arrêter le back, et le mot de passe n'a pas à sortir du
# conteneur (authentification locale du conteneur `db`).
db() { compose exec -T db "$@"; }

# Variable hors de la fonction : le nettoyage de fin de script la lit encore.
workdir=""
restart_back=""
cleanup() {
  local status=$?
  if [[ -n "$restart_back" ]]; then compose start back >/dev/null || echo "ÉCHEC: back non relancé" >&2; fi
  if [[ -n "$workdir" ]]; then rm -rf "$workdir"; fi
  exit "$status"
}
trap cleanup EXIT

# backup [copie] : sauvegarde datée ; avec « copie », le même fichier est aussi déposé sous cette clé.
backup() {
  workdir=$(mktemp -d)
  local name copy=${1:-}
  name="microcrm-$(date -u +%Y%m%dT%H%M%SZ).dump"
  db pg_dump -U microcrm -d microcrm --format=custom >"$workdir/$name"
  # Une sauvegarde vide ou illisible ne doit pas partir vers S3 : pg_restore --list la lit sans rien restaurer.
  db pg_restore --list <"$workdir/$name" >/dev/null
  aws s3 cp --only-show-errors --sse AES256 "$workdir/$name" "s3://$BUCKET/$name"
  if [[ -n "$copy" ]]; then
    aws s3 cp --only-show-errors --sse AES256 "$workdir/$name" "s3://$BUCKET/$copy"
    # Relue depuis S3 avant que quiconque détruise la machine.
    aws s3 cp --only-show-errors "s3://$BUCKET/$copy" "$workdir/relue"
    db pg_restore --list <"$workdir/relue" >/dev/null
  fi
  rm -rf "$workdir"
  workdir=""
  echo "Sauvegarde envoyée : $name${copy:+ (et $copy)}"
}

# restore_object <clé> : remplace les données par la sauvegarde.
restore_object() {
  local key=$1
  workdir=$(mktemp -d)
  # Copie téléchargée et lue AVANT d'effacer quoi que ce soit.
  aws s3 cp --only-show-errors "s3://$BUCKET/$key" "$workdir/dump"
  db pg_restore --list <"$workdir/dump" >/dev/null
  # Back arrêté : plus de connexion pendant que les tables sont remplacées. Relancé même si la restauration échoue.
  restart_back=oui
  compose stop back >/dev/null
  # Schéma vidé en entier : `--clean` laisserait les tables ajoutées par une version plus récente que la sauvegarde, et
  # la migration suivante (Flyway) échouerait dessus.
  db psql -U microcrm -d microcrm --quiet -v ON_ERROR_STOP=1 -c "DROP SCHEMA public CASCADE; CREATE SCHEMA public;" </dev/null
  db pg_restore -U microcrm -d microcrm --no-owner --exit-on-error --single-transaction <"$workdir/dump"
  up >/dev/null 2>&1
  restart_back=""
  echo "Restauration terminée : $key"
}

restore() {
  local name=$1
  [[ "$name" =~ ^microcrm-[0-9]{8}T[0-9]{6}Z\.dump$ ]] || { echo "Nom de sauvegarde invalide : $name" >&2; exit 2; }
  [[ "${CONFIRM:-}" = oui ]] || { echo "Les données actuelles seront effacées : relancer avec CONFIRM=oui" >&2; exit 2; }
  restore_object "$name"
}

# Au début d'une session, sur une machine neuve : rien à confirmer, il n'y a pas encore de données saisies.
restore_session() {
  local keys
  keys=$(aws s3api list-objects-v2 --bucket "$BUCKET" --query 'Contents[].Key' --output text)
  keys=$(tr '\t' '\n' <<<"$keys" | grep -v -e '^sessions/echeance$' -e '^None$' || true)
  if grep -qx "$last_session" <<<"$keys"; then
    restore_object "$last_session"
  elif [[ -n "$keys" ]]; then
    echo "ÉCHEC: le seau contient des sauvegardes mais pas de copie de session : choisir avec « $0 list », puis restore" >&2
    exit 1
  else
    echo "Première session : le seau est vide, la base part de zéro."
  fi
}

# Second filet contre l'oubli, indépendant de GitHub : la machine elle-même prévient quand elle dépasse son échéance.
check_expiry() {
  local deadline
  deadline=$(aws s3 cp --only-show-errors "s3://$BUCKET/sessions/echeance" - 2>/dev/null) || return 0
  if [[ ! "$deadline" =~ ^[0-9]+$ ]] || (($(date +%s) > deadline)); then
    aws sns publish --topic-arn "$ALERT_TOPIC" --subject "MicroCRM : production à arrêter" \
      --message "La production AWS a dépassé son échéance et reste facturée : scripts/aws/production_aws.sh stop" >/dev/null
    echo "Échéance dépassée : alerte envoyée."
  fi
}

deploy() {
  local front=$1 back=$2 digest
  for digest in "$front" "$back"; do
    [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "Empreinte invalide : $digest" >&2; exit 2; }
  done
  backup
  cp "$etc/images.env" "$etc/images.env.precedent"
  printf 'FRONT_IMAGE=%smicrocrm-front@%s\nBACK_IMAGE=%smicrocrm-back@%s\n' \
    "$IMAGE_PREFIX" "$front" "$IMAGE_PREFIX" "$back" >"$etc/images.env"
  if compose pull --quiet && up; then
    echo "Nouvelle version en service."
  else
    echo "ÉCHEC du déploiement : retour à la version précédente." >&2
    cp "$etc/images.env.precedent" "$etc/images.env"
    up
    # Les données ne sont pas rétablies d'office : si la version ratée a changé le schéma (Flyway), restaurer la sauvegarde.
    exit 1
  fi
}

[[ $# -ge 1 ]] || usage
case $1 in
  status) compose ps ;;
  backup) backup ;;
  list) aws s3 ls "s3://$BUCKET/" ;;
  restore) [[ $# -eq 2 ]] || usage; restore "$2" ;;
  save-session) backup "$last_session" ;;
  restore-session) restore_session ;;
  check-expiry) check_expiry ;;
  deploy) [[ $# -eq 3 ]] || usage; deploy "$2" "$3" ;;
  *) usage ;;
esac
