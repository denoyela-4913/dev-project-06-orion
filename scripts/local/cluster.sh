#!/usr/bin/env bash
# But: créer, supprimer ou montrer le cluster Kubernetes du poste, le même que celui de la CI (deploy/local/kind.yaml).
# Usage: scripts/local/cluster.sh <up|down|status> [kind|minikube]
#   up      crée le cluster s'il manque et y place le contexte kubectl
#   down    le supprime, avec ses données et l'état Terraform local
#   status  nœuds et espaces de noms
# Paramètres: LOCAL_CLUSTER (kind par défaut ; minikube : variante, profil « orion » à part).
set -euo pipefail

usage() { echo "Usage: $0 <up|down|status> [kind|minikube]" >&2; exit 2; }
[[ $# -ge 1 && $# -le 2 ]] || usage
action=$1
case $action in up | down | status) ;; *) usage ;; esac
# shellcheck source=../lib/lib_cluster.sh
. "$(dirname "$0")/../lib/lib_cluster.sh"
cluster_select "${2:-}" || usage
# shellcheck source=../lib/lib_versions.sh
. "$(dirname "$0")/../lib/lib_versions.sh"
if [[ $cluster_tool == kind ]]; then warn_tool_versions kind; fi
command -v "$cluster_tool" >/dev/null ||
  { echo "$cluster_tool est absent (versions : README, « Prérequis »)." >&2; exit 1; }

case $action in
  up)
    cluster_up
    echo "Cluster prêt ($cluster_context). Installer : scripts/local/deploy.sh staging"
    ;;
  down) cluster_down ;;
  status)
    cluster_require
    kubectl get nodes,namespaces
    ;;
esac
