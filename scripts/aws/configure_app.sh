#!/usr/bin/env bash
# But: installer ou reconfigurer l'application sur l'instance créée par deploy/terraform/aws, avec Ansible
# (deploy/ansible/application.yml) par Session Manager : aucun port entrant, aucune clé SSH. Terraform crée les
# ressources AWS, Ansible configure la machine : ce script fait le lien, pour le staging comme pour la production.
# Les fichiers copiés sont ceux du poste, y compris ce qui n'est pas commité.
# Usage (depuis la racine du dépôt, après `aws login` et `terraform apply`) :
#   scripts/aws/configure_app.sh <empreinte front> <empreinte back> [options d'ansible-playbook]
# Les empreintes sont celles du fichier images-digests.env de la version voulue. Rejouable : un second passage ne change
# rien. Sur une production en service, une nouvelle version se déploie par `microcrm deploy` (sauvegarde et retour
# arrière), pas par ce script.
# Paramètres: TF_STATE (défaut : deploy/terraform/aws/terraform.tfstate), TF_DIR (dossier d'une pile dont l'état est
# distant, comme deploy/terraform/aws-production : TF_STATE ne sert alors pas), IMAGE_PREFIX (défaut : le dépôt de `gh`),
# ANSIBLE_VENV (défaut : ~/.cache/orion-ansible, installé par scripts/aws/install_ansible.sh).
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
tf_dir=${TF_DIR:-$root/deploy/terraform/aws}
# Une pile à état distant (TF_DIR) lit son état par son backend : pas de fichier à désigner.
state_option=()
if [[ -z "${TF_DIR:-}" ]]; then state_option=(-state="${TF_STATE:-$tf_dir/terraform.tfstate}"); fi
venv=${ANSIBLE_VENV:-$HOME/.cache/orion-ansible}

fail() {
  echo "ÉCHEC: $*" >&2
  exit 1
}

[[ $# -ge 2 && "$1" =~ ^sha256:[0-9a-f]{64}$ && "$2" =~ ^sha256:[0-9a-f]{64}$ ]] ||
  fail "usage : $0 <empreinte front sha256:…> <empreinte back sha256:…>"
front=$1 back=$2
shift 2

if [[ -x "$venv/bin/ansible-playbook" ]]; then PATH="$venv/bin:$PATH"; fi
export ANSIBLE_COLLECTIONS_PATH=${ANSIBLE_COLLECTIONS_PATH:-$venv/collections}
command -v ansible-playbook >/dev/null || fail "Ansible absent : lancer scripts/aws/install_ansible.sh"

prefix=${IMAGE_PREFIX:-}
if [[ -z "$prefix" ]]; then
  repository=$(gh repo view --json nameWithOwner --jq .nameWithOwner) || fail "dépôt introuvable : définir IMAGE_PREFIX"
  prefix="ghcr.io/${repository,,}/"
fi

output() { terraform -chdir="$tf_dir" output "${state_option[@]}" -raw "$1" || fail "sortie Terraform « $1 » absente : terraform apply d'abord"; }

instance=$(output instance_id)
bucket=$(output backup_bucket)
transfer=$(output transfer_bucket)
region=$(output region)
url=$(output url)
# Vide ou absent : la pile a son propre sujet d'alerte, la machine n'envoie pas d'alerte d'échéance.
alert_topic=$(terraform -chdir="$tf_dir" output "${state_option[@]}" -raw alert_topic 2>/dev/null) || alert_topic=""

# L'inventaire ne contient que l'instance : il n'est pas gardé, l'état Terraform reste la seule source.
inventory=$(mktemp)
trap 'rm -f "$inventory"' EXIT
cat >"$inventory" <<INVENTAIRE
[orion]
$instance

[orion:vars]
ansible_connection=community.aws.aws_ssm
ansible_aws_ssm_instance_id=$instance
ansible_aws_ssm_region=$region
ansible_aws_ssm_bucket_name=$transfer
ansible_aws_ssm_s3_addressing_style=virtual
ansible_aws_ssm_timeout=900
ansible_python_interpreter=/usr/bin/python3
INVENTAIRE

cd "$root/deploy/ansible"
ansible-playbook -i "$inventory" application.yml \
  -e "microcrm_front_digest=$front" -e "microcrm_back_digest=$back" -e "microcrm_image_prefix=$prefix" \
  -e "microcrm_bucket=$bucket" -e "microcrm_region=$region" -e "microcrm_public_url=$url" \
  -e "microcrm_alert_topic=$alert_topic" "$@"
