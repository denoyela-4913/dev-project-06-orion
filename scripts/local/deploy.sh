#!/usr/bin/env bash
# But: installer ou mettre à niveau MicroCRM sur le cluster du poste, avec le même Terraform et le même chart que la CI
# et que la production.
# Fonctionnement: construit les images, les charge dans le cluster, applique Terraform puis teste le déploiement. Une
# mise à niveau ou une suppression du staging sauvegarde d'abord ses données (dans ./backups).
# Usage: scripts/local/deploy.sh <dev|staging> [open|destroy]
#   (rien)   installe, ou met à niveau
#   open     port-forward vers http://localhost:8080 (Ctrl+C pour arrêter)
#   destroy  supprime l'environnement ET ses données
# Retour arrière à la main : scripts/deploy/rollback.sh microcrm-<environnement>
# Paramètres: LOCAL_CLUSTER (kind ou minikube), SKIP_BUILD=1 (réutilise les images `microcrm-*:local`), LOCAL_PORT.
# Le cluster doit exister : scripts/local/cluster.sh up.
set -euo pipefail

usage() { echo "Usage: $0 <dev|staging> [open|destroy]" >&2; exit 2; }
[[ $# -ge 1 && $# -le 2 ]] || usage
environment=$1
action=${2:-apply}
case $environment in dev | staging) ;; *) usage ;; esac
case $action in apply | open | destroy) ;; *) usage ;; esac

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/lib_cluster.sh
. "$here/../lib/lib_cluster.sh"
# shellcheck source=../lib/lib_tf_local.sh
. "$here/../lib/lib_tf_local.sh"
cluster_select || usage
cluster_require
# shellcheck source=../lib/lib_versions.sh
. "$here/../lib/lib_versions.sh"
warn_tool_versions helm terraform

namespace=microcrm-$environment
state="$(cluster_state_dir)/$environment.tfstate"
installed() { helm status microcrm -n "$namespace" >/dev/null 2>&1; }
# backup.sh réussit sans rien écrire quand il ne voit pas la base (kubectl en échec, par exemple) : le fichier est exigé.
backup_staging() {
  [[ $environment == staging && "${SKIP_BACKUP:-0}" != 1 ]] && installed || return 0
  local marker written
  marker=$(mktemp)
  "$here/../deploy/backup.sh" "$namespace"
  written=$(find "${BACKUP_DIR:-backups}" -name "$namespace-*.dump" -size +0 -newer "$marker" 2>/dev/null || true)
  rm -f "$marker"
  [[ -n $written ]] || { echo "Aucune sauvegarde écrite : le staging n'est pas modifié." >&2; exit 1; }
}

case $action in
  open)
    port=${LOCAL_PORT:-8080}
    echo "Application sur http://localhost:$port (Ctrl+C pour arrêter)"
    exec kubectl -n "$namespace" port-forward service/microcrm-front "$port:80"
    ;;
  destroy)
    backup_staging
    tf_local destroy "$environment" "$state" "$cluster_context" -var image_tag=destruction
    ;;
  apply)
    backup_staging
    if [[ "${SKIP_BUILD:-0}" != 1 ]]; then IMAGE_TAG=local "$here/../release/build_images.sh"; fi
    tag=$(local_image_tag local)
    cluster_load local "$tag"
    tf_local apply "$environment" "$state" "$cluster_context" -var "image_tag=$tag"
    "$here/../deploy/verify_deployment.sh" "$namespace"
    echo "Pour ouvrir l'application : scripts/local/deploy.sh $environment open"
    ;;
esac
