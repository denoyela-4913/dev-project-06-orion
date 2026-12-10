#!/usr/bin/env bash
# But: mesurer le comportement de l'application sous charge dans un cluster (minikube ou kind), pour dimensionner les
# instances et décider d'un HPA. Lecture seule (scripts/essais/charge/lecture.js).
# Fonctionnement: ouvre un port-forward vers le front, lance k6 une fois par palier (durée fixe), relève toutes les 10 s
# la consommation des pods (`kubectl top`, metrics-server requis) et résume chaque palier: requêtes, débit, échecs,
# p95, CPU maximal du back en pourcentage de sa requête (la base du calcul d'un HPA). Écrit aussi un rapport
# HTML par palier (graphiques du tableau de bord de k6).
# Usage: scripts/essais/essai_charge.sh <espace de noms> [paliers de VUS, défaut « 10 30 60 »]
# Paramètres: DUREE (défaut 2m), PAUSE, PERSONNES, ORGANISATIONS (voir lecture.js), LOCAL_PORT (défaut 18081), SORTIE
# (dossier des résultats, défaut un dossier temporaire), BASE (URL du front déjà joignable, par exemple un NodePort:
# évite le port-forward, qui ne vise qu'un pod).
# Garde-fou du poste: le palier est interrompu, et la campagne arrêtée, si la mémoire disponible passe sous MEM_MIN_MO
# (défaut 1000) ou si la charge moyenne sur une minute dépasse CHARGE_MAX (défaut: nombre de cœurs moins 1) trois
# relevés de suite.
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

forward=""
sonde=""
garde=""
trap 'kill $forward $sonde $garde 2>/dev/null || true' EXIT
base=${BASE:-}
if [[ -z "$base" ]]; then
  kubectl -n "$namespace" port-forward service/microcrm-front "$port:80" >/dev/null &
  forward=$!
  base="http://localhost:$port"
fi
mem_min=${MEM_MIN_MO:-1000}
charge_max=${CHARGE_MAX:-$(($(nproc) - 1))}
until curl --silent --fail --max-time 3 "$base/api/actuator/health/readiness" >/dev/null 2>&1; do sleep 1; done

cpu_demande=$(kubectl -n "$namespace" get deployment microcrm-back -o jsonpath='{.spec.template.spec.containers[0].resources.requests.cpu}')
echo "Espace de noms: $namespace, durée par palier: $duree, requête CPU du back: $cpu_demande"
echo "Instances: back $(kubectl -n "$namespace" get deployment microcrm-back -o jsonpath='{.status.readyReplicas}'), front $(kubectl -n "$namespace" get deployment microcrm-front -o jsonpath='{.status.readyReplicas}')"

for vus in "${paliers[@]}"; do
  echo
  echo "===== Palier: $vus utilisateurs simultanés, $duree ====="
  top="$sortie/top-$vus.txt"
  : >"$top"
  (while true; do
    date +'# %T' >>"$top"
    kubectl top pods -n "$namespace" --no-headers >>"$top" 2>/dev/null || true
    sleep 15
  done) &
  sonde=$!
  # Rapport HTML du tableau de bord de k6 (graphiques), sans ouvrir de serveur (port -1).
  K6_WEB_DASHBOARD=true K6_WEB_DASHBOARD_PORT=-1 K6_WEB_DASHBOARD_EXPORT="$sortie/k6-$vus.html" \
    k6 run --quiet --summary-export "$sortie/k6-$vus.json" -e "BASE=$base" -e "VUS=$vus" -e "DUREE=$duree" \
    -e "PAUSE=${PAUSE:-0.1}" -e "PERSONNES=${PERSONNES:-0}" -e "ORGANISATIONS=${ORGANISATIONS:-0}" \
    "$here/charge/lecture.js" >"$sortie/k6-$vus.txt" 2>&1 &
  injecteur=$!
  poste="$sortie/poste-$vus.txt"
  : >"$poste"
  rm -f "$sortie/arret"
  (
    depassements=0
    while kill -0 "$injecteur" 2>/dev/null; do
      mem=$(awk '/MemAvailable/ {print int($2 / 1024)}' /proc/meminfo)
      charge=$(cut -d' ' -f1 /proc/loadavg)
      echo "$(date +%T) charge=$charge memoire_disponible_mo=$mem" >>"$poste"
      if awk -v c="$charge" -v m="$charge_max" 'BEGIN {exit !(c > m)}'; then
        depassements=$((depassements + 1))
      else
        depassements=0
      fi
      if [[ $mem -lt $mem_min || $depassements -ge 3 ]]; then
        echo "charge=$charge memoire=$mem" >"$sortie/arret"
        kill -INT "$injecteur" 2>/dev/null || true
        break
      fi
      sleep 10
    done
  ) &
  garde=$!
  wait "$injecteur" || echo "(k6: seuils franchis ou palier interrompu, voir le résumé)"
  kill "$garde" 2>/dev/null || true
  garde=""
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
print(f"  latence: médiane {duree['med']:.0f} ms, p95 {duree['p(95)']:.0f} ms, p99 {duree['p(99)']:.0f} ms, max {duree['max']:.0f} ms")
for pod, cpu in sorted(maxi.items()):
    print(f"  CPU maximal de {pod}: {cpu}m, soit {cpu / cpu_demande * 100:.0f} % de la requête ({cpu_demande}m)")
PY
  awk -F'[= ]' '{if ($3 > c) c = $3; if (m == "" || $5 < m) m = $5} END {printf "  poste: charge maximale %.1f, mémoire disponible minimale %d Mo\n", c, m}' "$poste"
  if [[ -f "$sortie/arret" ]]; then
    echo "ARRÊT: limite du poste approchée ($(cat "$sortie/arret")); paliers suivants non lancés." >&2
    break
  fi
  sleep 20 # laisser retomber la charge entre deux paliers
done
echo
echo "Résultats détaillés: $sortie"
