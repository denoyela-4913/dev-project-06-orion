#!/usr/bin/env bash
# But: créer, vérifier, interroger et détruire la machine d'ELK sur AWS. Terraform (deploy/terraform/elk) crée les
# ressources, Ansible (deploy/ansible/elk_installer.yml) installe ELK par Session Manager : aucun port entrant.
# Usage (depuis la racine du dépôt, après `aws login`) :
#   scripts/aws/elk_aws.sh <commande> <staging|production> [--application]
#     plan      montre ce qui serait créé ; ne crée rien
#     create    crée la machine et installe ELK (rejouable). Avec --application (aussi pour « plan ») : dans le réseau
#               de l'application du même environnement, qui doit exister, pour recevoir ses journaux
#     connect   envoie à ELK les journaux de l'application : Filebeat sur son instance (deploy/ansible/journaux.yml) ou,
#               si elle tourne sur EKS, sur chaque nœud du cluster (deploy/ansible/journaux_eks.yml ; kubectl requis)
#     kibana    ouvre Kibana sur https://localhost:5601 par Session Manager (Ctrl+C pour fermer)
#     verify    échoue au premier contrôle en écart ; ne modifie rien
#     report    écrit l'état d'ELK et le résumé des journaux dans rapports-elk/<environnement>/ (ignoré par git)
#     export    copie journaux, mesures DORA et tableaux de bord dans ../elk-archives/<environnement>/<date>/ (hors du
#               dépôt : les journaux contiennent des adresses IP). À faire AVANT « destroy »
#     import    « import <environnement> <dossier> » : remet une telle archive dans l'ELK ; relançable
#     destroy   détruit tout et vérifie qu'il ne reste rien ; les données d'ELK sont PERDUES
# Un ELK par environnement, avec son état Terraform (<environnement>.tfstate) : un changement d'ELK s'essaie sur celui du
# staging, jamais sur celui qui surveille la production. La machine est FACTURÉE tant que `destroy` n'a pas réussi.
# Un ELK créé avec --application le reste jusqu'à « destroy ». Le détruire AVANT la pile de l'application : le groupe de
# sécurité de celle-ci ne peut pas disparaître tant qu'une règle d'ELK le désigne.
# Paramètres: AWS_PROFILE ; APP_STACK (nom de la pile de l'application ; défaut : microcrm-staging ou microcrm, la
# variable « name » de deploy/terraform/aws ; « <cluster>-eks » pour EKS (microcrm-eks-staging ou microcrm), reconnu seul
# quand le cluster existe) ; ELK_ARCHIVE_DIR (dossier des archives) ; ANSIBLE_VENV (défaut : ~/.cache/orion-ansible, installé par scripts/aws/install_ansible.sh).
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/lib_aws.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/lib_aws.sh" # log, fail, region
tf_dir="$root/deploy/terraform/elk"
command=${1:-}
environment=${2:-}
usage() {
  echo "Usage: $0 <plan|create|connect|kibana|verify|report|export|destroy> <staging|production> [--application]" >&2
  echo "       $0 import <staging|production> <dossier d'une archive>" >&2
  exit 2
}
option=${3:-}
[[ "$command" =~ ^(plan|create|connect|kibana|verify|report|export|import|destroy)$ && "$environment" =~ ^(staging|production)$ ]] ||
  usage
archive=''
if [[ "$command" == import ]]; then
  [[ -f "$option/manifest.json" && "$option" != *\'* ]] || usage
  archive=$(cd "$option" && pwd)
  option=''
fi
[[ -z "$option" || ("$option" == --application && "$command" =~ ^(plan|create)$) ]] || usage
name=microcrm-elk-$environment
state="$tf_dir/$environment.tfstate" # ignoré par git ; sans lui, Terraform ne sait plus quoi détruire
venv=${ANSIBLE_VENV:-$HOME/.cache/orion-ansible}
application=microcrm
eks_cluster=microcrm # cluster EKS du même environnement (scripts/aws/eks_aws.sh)
if [[ "$environment" == staging ]]; then
  application=microcrm-staging
  eks_cluster=microcrm-eks-staging
fi
application=${APP_STACK:-$application}
[[ "$application" =~ ^[a-z0-9-]+$ ]] || usage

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
  local network=()
  if [[ -n "$attached" ]]; then network=(-var "app_name=$application"); fi
  tf "$1" -no-color -input=false -state="$state" -var "environment=$environment" "${network[@]}" "${@:2}" ||
    fail "terraform $1"
}

playbook() {
  if [[ -x "$venv/bin/ansible-playbook" ]]; then PATH="$venv/bin:$PATH"; fi
  export ANSIBLE_COLLECTIONS_PATH=${ANSIBLE_COLLECTIONS_PATH:-$venv/collections}
  command -v ansible-playbook >/dev/null || fail "Ansible absent : lancer scripts/aws/install_ansible.sh"
  (cd "$root/deploy/ansible" && ansible-playbook -e "elk_aws_environment=$environment" "${@:2}" "$1") ||
    fail "Ansible : $1"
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

# Rattaché au réseau de l'application : demandé maintenant, ou déjà le cas d'après l'état Terraform.
attached=$option
if grep -qs '"app_to_elk"' "$state"; then attached=--application; fi

# Application sur EKS : sa pile s'appelle « <cluster>-eks ». L'état Terraform le retient (la destruction doit marcher
# même si le cluster a disparu) ; avant le premier rattachement, c'est l'existence du cluster qui le dit.
if [[ -n "$attached" && -z "${APP_STACK:-}" ]]; then
  if grep -qs "\"$eks_cluster-eks\"" "$state" ||
    [[ $(aws eks list-clusters --region "$region" --query "clusters[?@=='$eks_cluster']" --output text) == "$eks_cluster" ]]; then
    application=$eks_cluster-eks
  fi
fi

case $command in
  plan) terraform_do plan ;;
  create)
    log "ressources AWS de l'ELK $environment (Terraform) : la facturation commence"
    terraform_do apply -auto-approve
    log "installation d'ELK (Ansible)"
    if [[ -n "$attached" ]]; then
      # Logstash publie son port : seul le groupe de sécurité de l'application peut l'atteindre.
      playbook elk_installer.yml -e elk_logstash_bind=0.0.0.0
      log "pour recevoir les journaux de l'application : $0 connect $environment"
    else
      playbook elk_installer.yml
    fi
    log "ELK installé. La machine est FACTURÉE : $0 destroy $environment quand l'essai est fini."
    ;;
  connect)
    [[ -n "$attached" ]] || fail "ELK n'est pas dans le réseau de l'application : $0 create $environment --application"
    if [[ "$application" == *-eks ]]; then
      cluster=${application%-eks}
      # kubeconfig à part : le contexte courant de la personne qui lance n'est pas modifié.
      export KUBECONFIG="$root/logs/elk/kubeconfig-$cluster"
      mkdir -p "$root/logs/elk"
      aws eks update-kubeconfig --region "$region" --name "$cluster" --alias "$cluster" >/dev/null ||
        fail "accès au cluster $cluster"
      playbook journaux_eks.yml
    else
      playbook journaux.yml -e "elk_journaux_application=$application"
    fi
    ;;
  kibana)
    instance=$(aws ec2 describe-instances --region "$region" --filters "Name=tag:Projet,Values=$name" \
      "Name=instance-state-name,Values=running" --query 'Reservations[0].Instances[0].InstanceId' --output text)
    [[ -n "$instance" && "$instance" != None ]] || fail "aucune machine ELK en marche : $0 create $environment"
    log "Kibana : https://localhost:5601 (certificat de l'autorité d'ELK : le navigateur prévient). Compte microcrm_viewer."
    log "mot de passe : « aws ssm start-session --region $region --target $instance », puis"
    log "  sudo grep VIEWER_PASSWORD /opt/orion-elk/deploy/elk/.env"
    aws ssm start-session --region "$region" --target "$instance" \
      --document-name AWS-StartPortForwardingSession --parameters "portNumber=5601,localPortNumber=5601"
    ;;
  verify) playbook elk_verifier.yml ;;
  report) playbook elk_rapport.yml ;;
  export)
    destination="${ELK_ARCHIVE_DIR:-$root/../elk-archives}/$environment/$(date -u +%Y%m%dT%H%M%SZ)"
    (umask 077 && mkdir -p "$destination")
    destination=$(cd "$destination" && pwd)
    playbook elk_exporter.yml -e "elk_archive_dir='$destination'"
    log "Archive : $destination (contient des adresses IP : ne pas publier)"
    ;;
  import) playbook elk_importer.yml -e "elk_archive_dir='$archive'" ;;
  destroy)
    log "destruction de l'ELK $environment : ses données sont perdues"
    terraform_do destroy -auto-approve
    check_nothing_left
    ;;
esac
