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
if [[ "${SMOKE_INSECURE:-0}" = 1 ]]; then curl_options+=(--insecure); fi

fail() { echo "ÉCHEC: $*" >&2; exit 1; }

# expect <chemin> <en-tête> <valeur>
expect() {
  local headers
  headers=$(curl "${curl_options[@]}" "$base$1" | tr -d '\r') || fail "pas de réponse sur $1"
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
