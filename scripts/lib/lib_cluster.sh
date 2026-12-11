# shellcheck shell=bash
# Le cluster du poste et de la CI : kind par défaut, minikube en variante (LOCAL_CLUSTER). Seul endroit qui distingue
# les deux : tout le reste (Terraform, chart, scripts de déploiement) est identique. À inclure avec `.`.
# Les scripts qui l'utilisent créent et suppriment des ressources : ils ne visent que le cluster « orion ».

cluster_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cluster_name=orion
cluster_config="$cluster_root/deploy/local/kind.yaml"

# Fixe cluster_tool et cluster_context. Code 2 : outil inconnu.
cluster_select() {
  cluster_tool=${1:-${LOCAL_CLUSTER:-kind}}
  case $cluster_tool in
    kind) cluster_context=kind-$cluster_name ;;
    minikube) cluster_context=$cluster_name ;; # profil à part : le profil par défaut du poste n'est jamais touché
    *) echo "LOCAL_CLUSTER inconnu : $cluster_tool (kind ou minikube)" >&2; return 2 ;;
  esac
}

cluster_exists() {
  case $cluster_tool in
    kind) kind get clusters 2>/dev/null | grep -qx "$cluster_name" ;;
    minikube) minikube status -p "$cluster_name" >/dev/null 2>&1 ;;
  esac
}

cluster_require() {
  command -v "$cluster_tool" >/dev/null || { echo "$cluster_tool est absent." >&2; return 1; }
  cluster_exists || { echo "Pas de cluster : lancer « scripts/local/cluster.sh up $cluster_tool »." >&2; return 1; }
  [[ "$(kubectl config current-context)" = "$cluster_context" ]] ||
    { echo "Le contexte kubectl doit être « $cluster_context » : kubectl config use-context $cluster_context" >&2; return 1; }
}

# Un dossier d'état Terraform par cluster : il disparaît avec lui.
cluster_state_dir() {
  echo "${LOCAL_STATE_DIR:-$cluster_root/deploy/terraform/stacks/local/application/state}/$cluster_context"
}

cluster_kubernetes_version() {
  sed -n 's|.*image: kindest/node:\(v[0-9.]*\)@.*|\1|p' "$cluster_config" | head -n 1
}

cluster_up() {
  if ! cluster_exists; then
    rm -rf "$(cluster_state_dir)" # l'état d'un cluster disparu ferait échouer la prochaine installation
    case $cluster_tool in
      kind) kind create cluster --config "$cluster_config" --wait 180s ;;
      # Calico : le réseau par défaut de minikube ignore les NetworkPolicy. Un seul nœud : ses volumes ne suivent pas
      # un pod d'un nœud à l'autre.
      minikube)
        minikube start -p "$cluster_name" --kubernetes-version="$(cluster_kubernetes_version)" --cni=calico --memory=4g
        ;;
    esac
  elif [[ $cluster_tool == kind ]]; then
    kind export kubeconfig --name "$cluster_name"
  else
    minikube update-context -p "$cluster_name"
  fi
  kubectl config use-context "$cluster_context" >/dev/null
}

cluster_down() {
  case $cluster_tool in
    kind) kind delete cluster --name "$cluster_name" ;;
    minikube) minikube delete -p "$cluster_name" ;;
  esac
  rm -rf "$(cluster_state_dir)"
}

# Étiquette tirée du contenu des images : un code modifié donne une nouvelle étiquette, donc de nouveaux pods
# (avec une étiquette fixe, Helm ne verrait aucun changement et garderait l'ancienne version).
local_image_tag() {
  local source_tag=$1 ids
  ids=$(docker image inspect --format '{{.Id}}' "microcrm-back:$source_tag" "microcrm-front:$source_tag") || return 1
  echo "local-$(sha256sum <<<"$ids" | cut -c1-12)"
}

# Copie les images `microcrm-{back,front}:<étiquette source>` dans le cluster sous <étiquette cible>.
cluster_load() {
  local source_tag=$1 tag=$2 target
  for target in back front; do
    docker tag "microcrm-$target:$source_tag" "microcrm-$target:$tag"
    echo "Chargement de microcrm-$target:$tag dans le cluster…"
    case $cluster_tool in
      kind) kind load docker-image --name "$cluster_name" "microcrm-$target:$tag" ;;
      minikube) minikube image load -p "$cluster_name" "microcrm-$target:$tag" ;;
    esac
  done
}
