#!/usr/bin/env bash
# But: créer, vérifier, interroger et détruire la machine d'ELK sur AWS. Terraform (deploy/terraform/elk) crée les
# ressources, Ansible (deploy/ansible/elk_installer.yml) installe ELK par Session Manager : aucun port entrant.
# Usage (depuis la racine du dépôt, après `aws login`) :
#   scripts/aws/elk_aws.sh <commande> <staging|production>
#     plan      montre ce qui serait créé ; ne crée rien
#     create    crée la machine et installe ELK (rejouable)
#     verify    échoue au premier contrôle en écart ; ne modifie rien
#     report    écrit l'état d'ELK dans rapports-elk/<environnement>/ (ignoré par git)
#     destroy   détruit tout et vérifie qu'il ne reste rien ; les données d'ELK sont PERDUES
# Un ELK par environnement, avec son état Terraform (<environnement>.tfstate) : un changement d'ELK s'essaie sur celui du
# staging, jamais sur celui qui surveille la production. La machine est FACTURÉE tant que `destroy` n'a pas réussi.
# Paramètres: AWS_PROFILE ; ANSIBLE_VENV (défaut : ~/.cache/orion-ansible, installé par scripts/aws/install_ansible.sh).
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
tf_dir="$root/deploy/terraform/elk"
command=${1:-}
environment=${2:-}
usage() {
  echo "Usage: $0 <plan|create|verify|report|destroy> <staging|production>" >&2
  exit 2
}
[[ "$command" =~ ^(plan|create|verify|report|destroy)$ && "$environment" =~ ^(staging|production)$ ]] || usage
name=microcrm-elk-$environment
state="$tf_dir/$environment.tfstate" # ignoré par git ; sans lui, Terraform ne sait plus quoi détruire
region=eu-north-1
venv=${ANSIBLE_VENV:-$HOME/.cache/orion-ansible}

log() { echo "[$(date +%H:%M:%S)] $*"; }
fail() {
  log "ÉCHEC: $*" >&2
  exit 1
}

# Terraform ne lit pas la session `aws login` : il reçoit des identifiants temporaires, dans un sous-shell pour que
# l'environnement du script n'en garde rien. Ansible, lui, lit la session, qui se renouvelle : une installation peut
# durer plus que les 15 minutes de ces identifiants.
tf() (
  # shellcheck source=aws/env_credentials.sh
  . "$root/scripts/aws/env_credentials.sh" >/dev/null || fail "identifiants AWS : lancer aws login"
  unset AWS_PROFILE
  terraform -chdir="$tf_dir" "$@"
)

terraform_do() {
  tf init -input=false -lockfile=readonly >/dev/null || fail "terraform init"
  tf "$1" -no-color -input=false -state="$state" -var "environment=$environment" "${@:2}" || fail "terraform $1"
}

playbook() {
  if [[ -x "$venv/bin/ansible-playbook" ]]; then PATH="$venv/bin:$PATH"; fi
  export ANSIBLE_COLLECTIONS_PATH=${ANSIBLE_COLLECTIONS_PATH:-$venv/collections}
  command -v ansible-playbook >/dev/null || fail "Ansible absent : lancer scripts/aws/install_ansible.sh"
  (cd "$root/deploy/ansible" && ansible-playbook -e "elk_aws_environment=$environment" "$1") || fail "Ansible : $1"
}

# Contrôle indépendant de la destruction : on demande à AWS, ressource par ressource, ce qui existe encore.
check_nothing_left() {
  local left account
  left=$(aws ec2 describe-instances --region "$region" --filters "Name=tag:Projet,Values=$name" \
    "Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down" \
    --query 'Reservations[].Instances[].InstanceId' --output text)
  left+=$(aws ec2 describe-volumes --region "$region" --filters "Name=tag:Projet,Values=$name" \
    --query 'Volumes[].VolumeId' --output text)
  left+=$(aws ec2 describe-security-groups --region "$region" --filters "Name=group-name,Values=$name" \
    --query 'SecurityGroups[].GroupId' --output text)
  if aws iam get-role --role-name "$name" >/dev/null 2>&1; then left+=" rôle IAM $name"; fi
  account=$(aws sts get-caller-identity --query Account --output text)
  if aws s3api head-bucket --bucket "$name-$account" >/dev/null 2>&1; then left+=" compartiment S3 d'échange"; fi
  [[ -z "$left" ]] || fail "RESTES À SUPPRIMER À LA MAIN : $left"
  log "OK: plus aucune ressource d'ELK"
}

# Des variables d'identifiants périmées passeraient avant la session.
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN

case $command in
  plan) terraform_do plan ;;
  create)
    log "ressources AWS de l'ELK $environment (Terraform) : la facturation commence"
    terraform_do apply -auto-approve
    log "installation d'ELK (Ansible)"
    playbook elk_installer.yml
    log "ELK installé. La machine est FACTURÉE : $0 destroy $environment quand l'essai est fini."
    ;;
  verify) playbook elk_verifier.yml ;;
  report) playbook elk_rapport.yml ;;
  destroy)
    log "destruction de l'ELK $environment : ses données sont perdues"
    terraform_do destroy -auto-approve
    check_nothing_left
    ;;
esac
