#!/usr/bin/env bash
# But: job `dev-cluster` (workflow « Scripts développeur ») : exécuter réellement les scripts du poste
# (scripts/local/cluster.sh et deploy.sh), sur la variante minikube, que le job `staging` de la CI ne couvre pas.
# Fonctionnement: crée le cluster, puis en dev et en staging : installation, test de santé, mise à niveau vers de
# nouvelles images (même code, autre label de révision), suppression. En staging, une donnée créée doit survivre à la
# mise à niveau, qui doit d'abord l'avoir sauvegardée, puis au rollback lancé à la main (rollback.sh).
# Le script refuse de commencer si le cluster « orion » existe : il ne supprime que ce qu'il a créé.
# Scénario : un échec arrête le job (le cluster créé est supprimé dans tous les cas).
#   1. Cluster : créer
#   2. $env_name : installation            (dev, puis staging)
#   3. $env_name : mise à niveau
#   4. $env_name : rollback à la main      (staging seulement)
#   5. $env_name : suppression
# Usage: scripts/ci_local.sh dev-cluster       (Docker, Helm, Terraform, kubectl, minikube ou kind, Python 3, curl)
# Paramètres: LOCAL_CLUSTER (minikube par défaut) ; LOCAL_PORT (port de `open` pendant l'essai, défaut 18082).
set -euo pipefail
cd "$(dirname "$0")/../.."
export LOCAL_CLUSTER=${LOCAL_CLUSTER:-minikube}
# shellcheck source=../lib/lib_cluster.sh
. scripts/lib/lib_cluster.sh
# shellcheck source=lib_dev.sh
. scripts/ci/lib_dev.sh

cluster_select || exit 2
if cluster_exists; then
  echo "Le cluster « $cluster_name » ($cluster_tool) existe déjà : cet essai le supprimerait." >&2
  echo "  S'il ne contient rien à garder : scripts/local/cluster.sh down $cluster_tool" >&2
  exit 1
fi

backups=$(mktemp -d)
forward=""
cleanup() {
  local status=$?
  log_close_step "$status"
  if [[ -n $forward ]]; then kill "$forward" 2>/dev/null || true; fi
  if [[ $status -ne 0 ]]; then
    diagnostic "état du cluster après l'échec"
    kubectl get all,pvc -A || true
    kubectl get events -A --sort-by=.lastTimestamp | tail -40 || true
  fi
  scripts/local/cluster.sh down || true # absent au départ : tout ce qu'il contient vient de cet essai
  rm -rf "$backups"
  log_finish "$status"
}
trap cleanup EXIT
export BACKUP_DIR=$backups
port=${LOCAL_PORT:-18082}
base=http://localhost:$port
title "Cluster : créer"
scripts/local/cluster.sh up

# `open` ne rend pas la main : lancé en arrière-plan, puis arrêté. Il remplace son processus par kubectl.
open_app() {
  LOCAL_PORT=$port scripts/local/deploy.sh "$1" open >/dev/null &
  forward=$!
}
close_app() {
  kill "$forward"
  wait "$forward" 2>/dev/null || true
  forward=""
}
image_of() { kubectl -n "$1" get deployment microcrm-back -o jsonpath='{.spec.template.spec.containers[0].image}'; }

for env_name in dev staging; do
  namespace=microcrm-$env_name
  title "$env_name : installation"
  scripts/local/deploy.sh "$env_name"
  first=$(image_of "$namespace")
  open_app "$env_name"
  scripts/deploy/smoke_test.sh "$base"
  if [[ $env_name == staging ]]; then
    email=temoin-poste@example.net
    id=$(add_person "$base/api" "$email" "$base")
  fi
  close_app

  title "$env_name : mise à niveau"
  # Un autre label change l'identité des images, donc leur étiquette, sans toucher au code.
  IMAGE_REVISION="essai-mise-a-niveau-$$" scripts/local/deploy.sh "$env_name"
  [[ $(image_of "$namespace") != "$first" ]] || fail "la mise à niveau n'a pas remplacé l'image ($first)"
  pass "nouvelle image déployée : $(image_of "$namespace")"
  open_app "$env_name"
  scripts/deploy/smoke_test.sh "$base"
  if [[ $env_name == staging ]]; then
    has_person "$base/api" "$id" "$email"
    dump=$(find "$backups" -name "$namespace-*.dump" -size +0 | head -n 1)
    [[ -n $dump ]] || fail "aucune sauvegarde avant la mise à niveau"
    pass "les données ont été sauvegardées avant la mise à niveau"
  fi
  close_app

  if [[ $env_name == staging ]]; then
    title "$env_name : rollback à la main"
    scripts/deploy/rollback.sh "$namespace"
    [[ $(image_of "$namespace") == "$first" ]] || fail "le rollback n'a pas rétabli l'image $first"
    open_app "$env_name"
    scripts/deploy/smoke_test.sh "$base"
    has_person "$base/api" "$id" "$email"
    close_app
    pass "rollback.sh sans révision rétablit la version précédente, données comprises"
  fi

  title "$env_name : suppression"
  scripts/local/deploy.sh "$env_name" destroy
  if kubectl get namespace "$namespace" >/dev/null 2>&1; then fail "l'espace de noms existe encore"; fi
done
