#!/usr/bin/env bash
# But: vérifier que plusieurs instances du back partagent bien la même base et que le service tient les pannes.
# Fonctionnement, chaque étape devant réussir (environnement de test seulement: le script supprime un pod et relance
# le déploiement):
#   1. toutes les instances du back et du front sont prêtes;
#   2. une donnée écrite par une instance est lue de toutes (même base);
#   3. perte d'un pod du back: le service répond pendant tout le temps du retour à la normale;
#   4. mise à jour (rollout restart) du back: aucune requête échouée pendant la mise à jour.
# Les requêtes partent d'un pod du front, vers le service du back: elles sont réparties entre les instances prêtes, ce
# qu'un port-forward (collé à un seul pod) ne montre pas.
# Usage: scripts/essais/essai_replicas.sh <espace de noms> [release]
set -euo pipefail

[[ $# -ge 1 ]] || { echo "Usage: $0 <espace de noms> [release]" >&2; exit 2; }
namespace=$1
release=${2:-microcrm}
back="$release-back"
# Appels internes au cluster, de pod à pod: le TLS s'arrête à l'ingress, le service du back parle en clair (comme les
# sondes de santé de Kubernetes). Le schéma est une variable pour que l'exception soit écrite à un seul endroit.
scheme=http
base="$scheme://$back:8080"

fail() { echo "ÉCHEC: $*" >&2; exit 1; }
step() { echo; echo "== $*"; }
# Appel HTTP depuis le pod du front (BusyBox wget), vers le service du back.
from_front() { kubectl -n "$namespace" exec "deployment/$release-front" -- wget -q -O- -T 3 "$@"; }
ready() { kubectl -n "$namespace" get deployment "$1" -o jsonpath='{.status.readyReplicas}'; }
wanted() { kubectl -n "$namespace" get deployment "$1" -o jsonpath='{.spec.replicas}'; }

# Interroge le back en boucle pendant que `$@` s'exécute; échoue si une requête a échoué.
availability_during() {
  local errors=0 total=0 job
  "$@" &
  job=$!
  while kill -0 "$job" 2>/dev/null; do
    total=$((total + 1))
    from_front "$base/actuator/health/readiness" >/dev/null 2>&1 || errors=$((errors + 1)) # NOSONAR: appel interne au cluster (voir plus haut)
    sleep 0.5
  done
  wait "$job"
  # Une action rapide (cluster kind de la CI) peut finir avant les premières requêtes: la sonde continue jusqu'à un
  # minimum, sinon l'absence d'échec ne prouverait rien.
  while [[ $total -lt 12 ]]; do
    total=$((total + 1))
    from_front "$base/actuator/health/readiness" >/dev/null 2>&1 || errors=$((errors + 1)) # NOSONAR
    sleep 0.5
  done
  echo "Requêtes: $total, échecs: $errors"
  [[ $errors -eq 0 ]] || fail "$errors requête(s) échouée(s) sur $total"
}

step "Instances prêtes"
instances=$(wanted "$back")
[[ $instances -ge 2 ]] || fail "le back n'a qu'une instance (replicas=$instances)"
kubectl -n "$namespace" rollout status "deployment/$back" --timeout=180s >/dev/null
[[ "$(ready "$back")" = "$instances" ]] || fail "le back n'a pas toutes ses instances prêtes"
echo "Back: $(ready "$back")/$instances, front: $(ready "$release-front")/$(wanted "$release-front")"

step "Une base pour toutes les instances"
email="replicas-$$@example.invalid"
payload="{\"firstName\":\"Replicas\",\"lastName\":\"Test\",\"email\":\"$email\"}"
from_front --header 'Content-Type: application/json' --post-data "$payload" "$base/persons" >/dev/null || fail "écriture refusée" # NOSONAR
seen=0
for _ in $(seq 1 12); do
  if from_front "$base/persons/search/findByEmail?email=$email" | grep -qF "$email"; then seen=$((seen + 1)); fi # NOSONAR
done
[[ $seen -eq 12 ]] || fail "la donnée n'est lue que $seen fois sur 12 (instances aux bases différentes ?)"
echo "Donnée lue 12 fois sur 12, quelle que soit l'instance."

step "Perte d'un pod du back"
victim=$(kubectl -n "$namespace" get pods -l "app.kubernetes.io/component=back,app.kubernetes.io/instance=$release" \
  -o jsonpath='{.items[0].metadata.name}')
lose_pod() {
  kubectl -n "$namespace" delete pod "$victim" --wait=false >/dev/null
  # `rollout status` peut répondre « terminé » avant que le contrôleur ait vu la perte: on attend la fin du pod perdu.
  kubectl -n "$namespace" wait --for=delete "pod/$victim" --timeout=120s >/dev/null
  kubectl -n "$namespace" rollout status "deployment/$back" --timeout=180s >/dev/null
}
availability_during lose_pod
[[ "$(ready "$back")" = "$instances" ]] || fail "le pod perdu n'a pas été remplacé"

step "Mise à jour du back sans coupure"
rolling_restart() {
  kubectl -n "$namespace" rollout restart "deployment/$back" >/dev/null
  kubectl -n "$namespace" rollout status "deployment/$back" --timeout=240s >/dev/null
}
availability_during rolling_restart

echo
echo "Plusieurs instances éprouvées: base commune, perte d'un pod, mise à jour sans coupure."
