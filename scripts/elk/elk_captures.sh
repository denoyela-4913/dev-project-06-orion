#!/usr/bin/env bash
# But: vérifier dans un navigateur que les tableaux de bord de Kibana affichent des données, et les capturer dans
# artifacts/elk/captures/.
# Fonctionnement: lance e2e/elk/captures.mjs dans l'image Playwright des tests de bout en bout, sur le réseau Docker
# d'ELK. Le mot de passe du compte de lecture passe par l'environnement, jamais par la ligne de commande.
# Usage: scripts/elk/elk_captures.sh      (pile démarrée et trafic présent dans la dernière heure ; Docker requis)
# Paramètres: ELK_PROJECT (défaut microcrm-elk) ; CAPTURE_SINCE (ex. now-1s) impose la même période à tous les
# tableaux, pour vérifier que le contrôle échoue bien sur des panneaux vides.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
# Même image que scripts/dev/e2e.sh, pour un seul navigateur à tenir à jour.
image=$(sed -n 's/^PLAYWRIGHT_IMAGE="\(.*\)"$/\1/p' "$root/scripts/dev/e2e.sh")
[[ -n "$image" ]] || { echo "ÉCHEC: image Playwright introuvable dans scripts/dev/e2e.sh" >&2; exit 1; }
VIEWER_PASSWORD=$(sed -n 's/^VIEWER_PASSWORD=//p' "$root/deploy/elk/.env")
export VIEWER_PASSWORD
# Identifiants, nombre de panneaux et période, tirés de la définition même des tableaux de bord.
DASHBOARDS=$(cd "$root/scripts/elk" && python3 -B -c 'import json, elk_dashboards as d
import os
print(json.dumps([{"id": i, "panels": len(p), "since": os.environ.get("CAPTURE_SINCE") or s}
                  for i, _, s, p in d.DASHBOARDS]))')
export DASHBOARDS
output="$root/artifacts/elk/captures"
mkdir -p "$output"

docker run --rm --log-driver none --network "${ELK_PROJECT:-microcrm-elk}_default" --ipc host \
  --user "$(id -u):$(id -g)" -v "$root/e2e":/e2e -v "$output":/captures -w /e2e -e HOME=/tmp \
  -e VIEWER_PASSWORD -e DASHBOARDS \
  "$image" sh -c 'npm ci --ignore-scripts --no-audit --no-fund >/dev/null && node elk/captures.mjs'
