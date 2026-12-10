#!/usr/bin/env bash
# But: mesurer la chauffe du back (consommation CPU et latence juste après un démarrage), pour régler un HPA.
# Fonctionnement: redémarre les pods du back, attend 30 s sans trafic, applique une charge constante
# (scripts/essais/charge/lecture.js) et relève toutes les 5 s le temps CPU cumulé de chaque pod (cgroup v2, `cpu.stat`),
# d'où la consommation moyenne sur chaque intervalle, bien plus fine que `kubectl top` (environ une minute). Affiche par
# tranche de 10 s le CPU par pod, les p95 et p99 et le débit; écrit le résumé et le rapport HTML de k6.
# Usage: BASE=<URL du front> scripts/essais/mesurer_chauffe.sh <espace de noms>
# Paramètres: VUS (défaut 75), DUREE (défaut 4m), PERSONNES, ORGANISATIONS (voir lecture.js), SORTIE (dossier des
# résultats, défaut un dossier temporaire). Redémarre le back: réservé à un environnement jetable.
set -euo pipefail

[[ $# -eq 1 ]] || { echo "Usage: BASE=<URL> $0 <espace de noms>" >&2; exit 2; }
namespace=$1
base=${BASE:?BASE est obligatoire (URL du front)}
here="$(cd "$(dirname "$0")" && pwd)"
sortie=${SORTIE:-$(mktemp -d)}
mkdir -p "$sortie"
selecteur=app.kubernetes.io/component=back

kubectl -n "$namespace" rollout restart deployment/microcrm-back >/dev/null
kubectl -n "$namespace" rollout status deployment/microcrm-back --timeout=180s >/dev/null
voulus=$(kubectl -n "$namespace" get deployment microcrm-back -o jsonpath='{.spec.replicas}')
until [[ $(kubectl -n "$namespace" get pods -l "$selecteur" --no-headers | wc -l) -eq $voulus ]]; do sleep 2; done
mapfile -t pods < <(kubectl -n "$namespace" get pods -l "$selecteur" -o name)

: >"$sortie/cpu.txt"
(
  while true; do
    for pod in "${pods[@]}"; do
      usage=$(kubectl -n "$namespace" exec "$pod" -- cat /sys/fs/cgroup/cpu.stat 2>/dev/null |
        awk '/^usage_usec/ {print $2}') || true
      echo "$(date +%s.%N) ${pod#pod/} $usage" >>"$sortie/cpu.txt"
    done
    sleep 4.5
  done
) &
sonde=$!
trap 'kill "$sonde" 2>/dev/null || true' EXIT

sleep 30
debut=$(date +%s.%N)
K6_WEB_DASHBOARD=true K6_WEB_DASHBOARD_PORT=-1 K6_WEB_DASHBOARD_PERIOD=5s K6_WEB_DASHBOARD_EXPORT="$sortie/k6.html" \
  k6 run --quiet --out "csv=$sortie/k6.csv" -e "BASE=$base" -e "VUS=${VUS:-75}" -e "DUREE=${DUREE:-4m}" \
  -e "PERSONNES=${PERSONNES:-0}" -e "ORGANISATIONS=${ORGANISATIONS:-0}" "$here/charge/lecture.js" >"$sortie/k6.txt" 2>&1 ||
  echo "(k6: seuils franchis, voir le résumé)"

# Lecture par l'entrée standard et dossier courant: aucun chemin de la ligne de commande n'est ouvert par Python.
(cd "$sortie" && python3 - "$debut" <<'PY' | tee tranches.txt)
import collections, csv, sys
debut = float(sys.argv[1])
releves = collections.defaultdict(list)
for ligne in open("cpu.txt"):
    morceaux = ligne.split()
    if len(morceaux) == 3:
        releves[morceaux[1]].append((float(morceaux[0]), int(morceaux[2])))
cpu = collections.defaultdict(list)
for points in releves.values():
    for (t0, u0), (t1, u1) in zip(points, points[1:]):
        cpu[int(((t0 + t1) / 2 - debut) // 10) * 10].append((u1 - u0) / 1e6 / (t1 - t0) * 1000)
latences = collections.defaultdict(list)
for mesure in csv.DictReader(open("k6.csv")):
    if mesure["metric_name"] == "http_req_duration":
        latences[int((float(mesure["timestamp"]) - debut) // 10) * 10].append(float(mesure["metric_value"]))
print("début | CPU moyen par pod (m) | p95 (ms) | p99 (ms) | requêtes/s")
for tranche in sorted(cpu):
    valeurs = sorted(latences.get(tranche, []))
    def centile(q):
        return f"{valeurs[int(q * (len(valeurs) - 1))]:.0f}" if valeurs else "-"
    moyenne = sum(cpu[tranche]) / len(cpu[tranche])
    print(f"{tranche:>4} s | {moyenne:6.0f} | {centile(0.95):>5} | {centile(0.99):>5} | {len(valeurs) / 10:5.0f}")
PY
rm -f "$sortie/k6.csv" # volumineux (une ligne par requête et par métrique)
echo "Résultats détaillés: $sortie"
