#!/usr/bin/env bash
# But: mesurer le comportement de l'application sous charge dans un cluster (minikube ou kind), pour dimensionner les
# instances et décider d'un HPA. Lecture seule (scripts/charge/lecture.js).
# Fonctionnement: ouvre un port-forward vers le front, lance k6 une fois par palier (durée fixe), relève toutes les 10 s
# la consommation des pods (`kubectl top`, metrics-server requis) et résume chaque palier: requêtes, débit, échecs,
# p95, CPU maximal du back en pourcentage de sa requête (la base du calcul d'un HPA). Écrit aussi un rapport
# HTML par palier (graphiques du tableau de bord de k6).
# Usage: scripts/test_charge.sh <espace de noms> [paliers de VUS, défaut « 10 30 60 »]
# Paramètres: DUREE (défaut 2m), LOCAL_PORT (défaut 18081), SORTIE (dossier des résultats, défaut un dossier temporaire).
# Limite: le port-forward de kubectl passe par un seul flux et peut plafonner avant l'application: lire les résultats
# comme un ordre de grandeur, pas comme un maximum.
set -euo pipefail

[[ $# -ge 1 ]] || { echo "Usage: $0 <espace de noms> [paliers de VUS]" >&2; exit 2; }
namespace=$1
shift
paliers=("${@:-10 30 60}")
read -r -a paliers <<<"${paliers[*]}"
duree=${DUREE:-2m}
port=${LOCAL_PORT:-18081}
here="$(cd "$(dirname "$0")" && pwd)"
sortie=${SORTIE:-$(mktemp -d)}
mkdir -p "$sortie"

command -v k6 >/dev/null || { echo "k6 est requis." >&2; exit 1; }
# Des pods neufs n'ont pas de mesure pendant une à deux minutes: on attend celle du back avant de conclure.
for essai in {1..18}; do
  kubectl top pods -n "$namespace" 2>/dev/null | grep -q '^microcrm-back' && break
  [[ $essai -lt 18 ]] || { echo "metrics-server est requis (kubectl top): aucune mesure après 3 min." >&2; exit 1; }
  sleep 10
done

kubectl -n "$namespace" port-forward service/microcrm-front "$port:80" >/dev/null &
forward=$!
sonde=""
trap 'kill "$forward" $sonde 2>/dev/null || true' EXIT
until curl --silent --fail --max-time 3 "http://localhost:$port/api/actuator/health/readiness" >/dev/null 2>&1; do sleep 1; done

cpu_demande=$(kubectl -n "$namespace" get deployment microcrm-back -o jsonpath='{.spec.template.spec.containers[0].resources.requests.cpu}')
echo "Espace de noms: $namespace, durée par palier: $duree, requête CPU du back: $cpu_demande"
echo "Instances: back $(kubectl -n "$namespace" get deployment microcrm-back -o jsonpath='{.status.readyReplicas}'), front $(kubectl -n "$namespace" get deployment microcrm-front -o jsonpath='{.status.readyReplicas}')"

for vus in "${paliers[@]}"; do
  echo
  echo "===== Palier: $vus utilisateurs simultanés, $duree ====="
  top="$sortie/top-$vus.txt"
  : >"$top"
  (while true; do kubectl top pods -n "$namespace" --no-headers >>"$top" 2>/dev/null; sleep 10; done) &
  sonde=$!
  # Rapport HTML du tableau de bord de k6 (graphiques), sans ouvrir de serveur (port -1).
  K6_WEB_DASHBOARD=true K6_WEB_DASHBOARD_PORT=-1 K6_WEB_DASHBOARD_EXPORT="$sortie/k6-$vus.html" \
    k6 run --quiet --summary-export "$sortie/k6-$vus.json" -e "BASE=http://localhost:$port" -e "VUS=$vus" -e "DUREE=$duree" \
    "$here/charge/lecture.js" >"$sortie/k6-$vus.txt" 2>&1 || echo "(seuils k6 franchis, voir le résumé)"
  kill "$sonde" 2>/dev/null || true
  sonde=""
  python3 - "$sortie/k6-$vus.json" "$top" "$cpu_demande" <<'PY'
import json, re, sys
resume = json.load(open(sys.argv[1]))["metrics"]
duree = resume["http_req_duration"]
total = resume["http_reqs"]
echecs = resume["http_req_failed"]["value"] * 100
cpu_demande = int(sys.argv[3].rstrip("m"))
maxi = {}
for ligne in open(sys.argv[2]):
    morceaux = ligne.split()
    if len(morceaux) >= 3 and morceaux[0].startswith("microcrm-back"):
        maxi[morceaux[0]] = max(maxi.get(morceaux[0], 0), int(morceaux[1].rstrip("m")))
print(f"  requêtes: {total['count']:.0f}, débit: {total['rate']:.1f}/s, échecs: {echecs:.2f} %")
print(f"  latence: médiane {duree['med']:.0f} ms, p95 {duree['p(95)']:.0f} ms, max {duree['max']:.0f} ms")
for pod, cpu in sorted(maxi.items()):
    print(f"  CPU maximal de {pod}: {cpu}m, soit {cpu / cpu_demande * 100:.0f} % de la requête ({cpu_demande}m)")
PY
  sleep 20 # laisser retomber la charge entre deux paliers
done
echo
echo "Résultats détaillés: $sortie"
