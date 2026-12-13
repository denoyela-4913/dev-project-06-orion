#!/usr/bin/env bash
# But: vérifier les en-têtes HTTP que le front ajoute à ses réponses (pages et API relayée).
# Fonctionnement: lit les en-têtes reçus et compare aux valeurs attendues. Volontairement à part de smoke_test.sh, qui
# sert aussi à vérifier un rollback vers une version publiée avant ces en-têtes.
# Usage: scripts/essais/check_entetes.sh <URL du front>     ex.: scripts/essais/check_entetes.sh http://localhost:4280
# Paramètres: SMOKE_INSECURE=1 accepte un certificat non reconnu (autorité interne de Caddy).
set -euo pipefail

base=${1:?Usage: $0 <URL du front>}
base=${base%/}
curl_options=(--silent --show-error --max-time 10 --output /dev/null --dump-header -)
insecure=()
if [[ "${SMOKE_INSECURE:-0}" = 1 ]]; then insecure=(--insecure); fi

fail() { echo "ÉCHEC: $*" >&2; exit 1; }

# expect <chemin> <en-tête> <valeur>
expect() {
  local headers
  headers=$(curl "${curl_options[@]}" "${insecure[@]}" "$base$1" | tr -d '\r') || fail "pas de réponse sur $1"
  grep -qixF "$2: $3" <<<"$headers" || fail "$1 : en-tête « $2: $3 » absent"
}

# En-têtes de sécurité : pas de devinette du type de contenu, pas d'affichage dans le cadre d'un autre site, et
# seule l'origine transmise aux autres sites (le chemin peut contenir un identifiant).
for path in / /api/organizations; do
  expect "$path" X-Content-Type-Options nosniff
  expect "$path" X-Frame-Options DENY
  expect "$path" Referrer-Policy strict-origin-when-cross-origin
done
echo "OK: en-têtes de sécurité présents sur les pages et l'API"

# Cache du navigateur : la page est revalidée à chaque visite (sinon l'ancienne reste après une mise à jour ou un
# rollback) ; les fichiers au nom haché, qui ne changent jamais, sont gardés.
for path in / /persons/1; do
  expect "$path" Cache-Control no-cache
done
page=$(curl --silent --show-error --fail --max-time 10 "${insecure[@]}" "$base/") || fail "page d'accueil"
script=$(grep -oE 'main-[A-Z0-9]{8}\.js' <<<"$page" | head -n 1) || fail "script principal introuvable dans la page"
expect "/$script" Cache-Control "public, max-age=31536000, immutable"
# Fichier d'une autre version, demandé pendant une mise à jour : il ne doit pas recevoir la page (gardée un an à la place
# du script), mais une erreur.
status=$(curl --silent --show-error --max-time 10 "${insecure[@]}" --output /dev/null -w '%{http_code}' "$base/main-AAAAAAAA.js")
[[ "$status" = 404 ]] || fail "un fichier haché absent répond $status au lieu de 404"
echo "OK: page revalidée, fichiers hachés gardés, fichier haché absent en 404"
