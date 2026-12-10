#!/usr/bin/env bash
# But: vérifier que le front, quand il fait confiance à un proxy, journalise l'adresse que ce proxy a vue, et pas une
# adresse écrite par le client. Le cas sans proxy de confiance est contrôlé par scripts/essais/check_logs.sh.
# Fonctionnement: le front doit tourner avec un TRUSTED_PROXIES couvrant l'adresse d'où part cette requête, qui joue
# alors le rôle du proxy. X-Forwarded-For porte à gauche une adresse inventée par le « client », à droite celle que le
# proxy a ajoutée. Le journal d'accès doit donner la seconde comme client_ip, et garder le proxy en remote_ip.
# Usage: scripts/essais/check_proxy.sh <URL du front> <commande compose...>
#   ex. : TRUSTED_PROXIES=private_ranges scripts/compose.sh dev up -d --wait front
#         scripts/essais/check_proxy.sh http://localhost:4280 scripts/compose.sh dev
set -euo pipefail

[[ $# -ge 2 ]] || { echo "Usage: $0 <URL du front> <commande compose...>" >&2; exit 2; }
base=${1%/}
shift
compose=("$@")

# Plages réservées à la documentation : aucune machine réelle ne les porte.
forged_ip=198.51.100.9
visitor_ip=203.0.113.77
marker="/api/persons/proxy$$"

curl --silent --max-time 15 --output /dev/null -H "X-Forwarded-For: $forged_ip, $visitor_ip" "$base$marker" ||
  { echo "ÉCHEC: envoi impossible" >&2; exit 1; }

line=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
  line=$("${compose[@]}" logs --no-log-prefix front 2>&1 | grep -F "\"uri\":\"$marker\"" | grep -F http.log.access || true)
  [[ -n "$line" ]] && break
  sleep 1
done
[[ -n "$line" ]] || { echo "ÉCHEC: requête absente du journal d'accès" >&2; exit 1; }
grep -q -F "\"client_ip\":\"$visitor_ip\"" <<<"$line" ||
  { echo "ÉCHEC: client_ip n'est pas l'adresse transmise par le proxy : $line" >&2; exit 1; }
if grep -q -F "$forged_ip" <<<"$line"; then
  echo "ÉCHEC: adresse écrite par le client reprise dans le journal : $line" >&2
  exit 1
fi
if grep -q -F "\"remote_ip\":\"$visitor_ip\"" <<<"$line"; then
  echo "ÉCHEC: remote_ip doit rester l'adresse du proxy : $line" >&2
  exit 1
fi
echo "OK: derrière un proxy de confiance, client_ip est l'adresse vue par ce proxy ; l'adresse inventée est écartée"
