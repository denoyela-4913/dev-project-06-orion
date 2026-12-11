# shellcheck shell=bash
# Terraform du poste et de la CI (deploy/terraform/stacks/local/application) : une seule façon de l'appeler, pour que le
# fichier de valeurs et le fichier d'état d'un environnement aillent toujours ensemble. À inclure avec `.`.

tf_local_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/deploy/terraform/stacks/local/application"

# tf_local <apply|destroy> <dev|staging> <fichier d'état> <contexte kubectl> [options]
tf_local() {
  local action=$1 environment=$2 state=$3 context=$4
  shift 4
  terraform -chdir="$tf_local_dir" init -input=false -lockfile=readonly -reconfigure \
    -backend-config="path=$state" >/dev/null
  terraform -chdir="$tf_local_dir" "$action" -input=false -auto-approve -var-file="envs/$environment.public.tfvars" \
    -var "kubeconfig_path=${KUBECONFIG:-$HOME/.kube/config}" -var "kube_context=$context" "$@"
}
