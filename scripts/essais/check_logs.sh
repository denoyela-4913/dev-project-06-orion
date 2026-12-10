#!/usr/bin/env bash
# But: vérifier sur une application déployée avec Docker Compose que ses journaux sont exploitables, avec l'adresse IP
# des visiteurs et sans adresse électronique.
# Fonctionnement: envoie des adresses témoins partout où un journal pourrait les recopier (paramètre, chemin,
# en-têtes, requête invalide, back arrêté), puis lit les journaux des deux conteneurs. Exige des journaux JSON, une
# ligne d'accès avec méthode, chemin, code, durée et adresse IP, aucune adresse électronique témoin et aucune ligne
# pour /healthz. Dans le journal du front : ni en-têtes, ni adresse IP annoncée par le client (X-Forwarded-For, sans
# proxy de confiance déclaré). Le back est arrêté puis relancé.
# Usage: scripts/essais/check_logs.sh <URL du front> <commande compose...>
#   ex. : scripts/essais/check_logs.sh http://localhost:4280 scripts/compose.sh dev
# Paramètres: SMOKE_INSECURE=1 accepte un certificat non reconnu (autorité interne de Caddy).
set -euo pipefail

[[ $# -ge 2 ]] || { echo "Usage: $0 <URL du front> <commande compose...>" >&2; exit 2; }
base=${1%/}
shift
compose=("$@")
curl_options=(--silent --max-time 15 --output /dev/null)
if [[ "${SMOKE_INSECURE:-0}" = 1 ]]; then curl_options+=(--insecure); fi

fail() { echo "ÉCHEC: $*" >&2; exit 1; }
pass() { echo "OK: $*"; }

# send <code attendu> <options de curl...> : l'envoi doit atteindre l'application, sinon l'absence de l'adresse dans
# les journaux ne prouverait rien. « echec » : n'importe quel code d'erreur.
send() {
  local expected=$1 code
  shift
  code=$(curl "${curl_options[@]}" --write-out '%{http_code}' "$@") || fail "envoi impossible : $*"
  if [[ $expected = echec ]]; then
    [[ $code -ge 400 ]] || fail "code d'erreur attendu, reçu $code : $*"
  else
    [[ $code = "$expected" ]] || fail "code $expected attendu, reçu $code : $*"
  fi
}

# Adresse propre à cet essai ; le « canari » se cherche aussi seul, au cas où l'adresse serait coupée.
canary="canari$$"
# Adresse IP inventée par le client : elle ne doit pas passer pour la sienne (plage réservée à la documentation).
forged_ip=203.0.113.77

send 404 "$base/api/persons/search/findByEmail?email=$canary-parametre@example.net"
send echec "$base/api/persons/$canary-chemin@example.net"
send echec "$base/api/persons/$canary-encode%40example.net"
send 200 -H "Referer: $base/?e=$canary-referent@example.net" -H "User-Agent: $canary-agent@example.net" \
  -H "X-Forwarded-For: $forged_ip" "$base/api/organizations"
send echec -H "Origin: $base" -H "Content-Type: $canary-type@example.net" -d x "$base/api/persons"
send 200 "$base/healthz"

# Back arrêté : l'erreur de relais de Caddy écrit la requête dans son propre journal.
"${compose[@]}" stop back >/dev/null 2>&1 || fail "arrêt du back"
send echec -H "X-Forwarded-For: $forged_ip" "$base/api/persons/search/findByEmail?email=$canary-arret@example.net"
"${compose[@]}" up -d --no-build --wait --wait-timeout 180 >/dev/null 2>&1 || fail "relance du back"

front=$("${compose[@]}" logs --no-log-prefix front 2>&1) || fail "journaux du front illisibles"
# Les journaux du back arrêté puis relancé sont conservés : le conteneur est le même.
back=$("${compose[@]}" logs --no-log-prefix back 2>&1) || fail "journaux du back illisibles"

for part in front back; do
  logs=${!part}
  if grep -q -F -- "$canary" <<<"$logs"; then
    fail "adresse témoin dans le journal du $part : $(grep -m 3 -F -- "$canary" <<<"$logs" | cut -c1-300)"
  fi
  if grep -v '^{' <<<"$logs" | grep -q .; then
    fail "ligne qui n'est pas du JSON dans le journal du $part : $(grep -v '^{' <<<"$logs" | head -n 3 | cut -c1-300)"
  fi
done
pass "aucune adresse électronique témoin, journaux en JSON"

# Les lignes témoins doivent exister : des journaux vides passeraient les contrôles précédents.
access=$(grep -F '"logger":"http.log.access' <<<"$front") || fail "aucun journal d'accès dans le front"
line=$(grep -m 1 -F '"uri":"/api/organizations"' <<<"$access") || fail "visite absente du journal d'accès"
for field in '"method":"GET"' '"status":200' '"duration":'; do
  grep -q -F -- "$field" <<<"$line" || fail "$field absent du journal d'accès : $line"
done
grep -q -F '"uri":"/api/persons/masque"' <<<"$access" || fail "le chemin portant une adresse n'est pas masqué"
grep -q -F '"logger":"http.log.error' <<<"$front" || fail "l'erreur de relais (back arrêté) n'est pas journalisée"
grep -q -F '"ecs":{"version"' <<<"$back" || fail "le journal du back n'est pas au format ECS"
grep -q -F 'Failed to convert' <<<"$back" || fail "l'erreur provoquée n'est pas dans le journal du back"
pass "visites et erreurs journalisées (méthode, chemin, code, durée)"

# L'adresse IP sert aux analyses : elle doit figurer sur la visite et sur l'erreur de relais.
relay=$(grep -F '"logger":"http.log.error' <<<"$front")
for field in remote_ip client_ip; do
  grep -q -E "\"$field\":\"[0-9a-fA-F.:]+\"" <<<"$line" || fail "$field absent du journal d'accès : $line"
  grep -q -E "\"$field\":\"[0-9a-fA-F.:]+\"" <<<"$relay" || fail "$field absent de l'erreur de relais"
done
if grep -q -F -- "$forged_ip" <<<"$front"; then fail "adresse IP annoncée par le client reprise dans le journal"; fi
if grep -q -E '"(remote_port|headers|resp_headers)"' <<<"$front"; then
  fail "port source ou en-têtes présents dans le journal du front"
fi
if grep -q -F '"uri":"/healthz"' <<<"$front"; then fail "les sondes /healthz ne doivent pas être journalisées"; fi
pass "adresse IP du visiteur présente, ni en-têtes ni adresse IP inventée, sondes écartées"
