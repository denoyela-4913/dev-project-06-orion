#!/usr/bin/env bash
# But: ouvrir et fermer une session de MicroCRM sur EKS (production ou staging). Les données passent d'une session à la
# suivante par la copie <dossier de session>/derniere.dump du seau permanent (deploy/terraform/aws-production-base).
# Fonctionnement: `start` crée le cluster (deploy/terraform/aws-eks), y installe l'application (stacks/aws/eks-application), reprend la
# dernière session et fixe l'échéance ; pendant une session, il sauvegarde puis met à niveau par
# scripts/deploy/deploy.sh, qui revient en arrière si la version ne répond pas. `stop` sauvegarde, détruit
# l'application (et ses volumes), puis le cluster. Échéance, contrôles et empreintes sont ceux de scripts/lib/lib_aws.sh,
# commune à toutes les cibles : ce script ne charge aucun code d'EC2.
# Usage (depuis la racine du dépôt, après `aws login`) :
#   scripts/aws/eks_aws.sh <plan|start [version]|stop [--sans-sauvegarde]|expire|abandon|extend <heures>|status>
# Le cluster est FACTURÉ tant que `stop` n'a pas réussi. Rollback à la main, session ouverte :
#   aws eks update-kubeconfig --region eu-north-1 --name microcrm && scripts/deploy/rollback.sh microcrm-production
# Paramètres: EKS_ENV (production par défaut, ou staging) ; PRODUCTION_DUREE_HEURES (défaut 8, de 1 à 168) ;
# EKS_ADMIN_ARN (administrateur à inscrire quand c'est la CI qui crée le cluster) ; SKIP_STAGING_CHECK=1 ; AWS_PROFILE.
# shellcheck source=../lib/lib_aws.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/lib_aws.sh"

environment=${EKS_ENV:-production}
case $environment in
  production) name=microcrm ;;
  # Tout porte ce nom : cluster, seaux permanents (état, sauvegardes), rôles IAM, rôle de la CI. Rien n'est partagé avec le
  # staging EC2, dont la répétition crée et vide « microcrm-staging-sauvegardes-… » (essai du 11/12/2026).
  staging) name=microcrm-eks-staging ;;
  *) echo "EKS_ENV : staging ou production (reçu « $environment »)" >&2; exit 2 ;;
esac
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
namespace=microcrm-$environment
url=http://localhost:18080 # origine du navigateur, par `kubectl port-forward` (variable public_url d'eks-application)
export PRODUCTION_DUREE_HEURES=${PRODUCTION_DUREE_HEURES:-8} # EKS coûte plus cher qu'une instance
app_version=destruction app_front="" app_back="" # remplis par cmd_start ; Terraform les exige même pour détruire

# Les identifiants d'`aws login` durent 15 minutes ; créer ou détruire un cluster dure plus. Hors CI, Terraform et
# kubectl reçoivent donc un profil qui en redemande à la session (`credential_process`), et non des variables figées.
# Dans GitHub Actions, ceux du rôle (étape OIDC) durent assez : rien ne change. Le fichier écrit ne contient aucun secret.
credentials() {
  if [[ -z "${GITHUB_ACTIONS:-}" && "${AWS_PROFILE:-}" != orion-session ]]; then
    local origin=${profile:-${AWS_PROFILE:-default}} config=${AWS_CONFIG_FILE:-$HOME/.aws/config}
    local session="$root/logs/production-aws/aws-session.config"
    mkdir -p "${session%/*}"
    printf '[profile orion-session]\nregion = %s\ncredential_process = env AWS_CONFIG_FILE="%s" aws configure export-credentials --profile %s --format process\n' \
      "$region" "$config" "$origin" >"$session"
    unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_CREDENTIAL_EXPIRATION
    export AWS_CONFIG_FILE=$session AWS_PROFILE=orion-session
  fi
  aws sts get-caller-identity >/dev/null 2>&1 ||
    fail "identifiants AWS refusés (session expirée ?) : refaire aws login, ou relancer le workflow. Le cluster reste FACTURÉ tant que « $0 stop » n'a pas réussi"
}

check_tools() {
  local tool
  for tool in aws terraform gh curl kubectl helm python3; do
    command -v "$tool" >/dev/null || fail "outil absent : $tool"
  done
}

# --- AWS, cluster et Terraform -------------------------------------------------------------------------------------
cluster() { aws eks list-clusters --region "$region" --query "clusters[?@=='$name']" --output text; }
# Les commandes expire, abandon, extend et status de lib_aws.sh demandent « la machine » : ici, le cluster.
instance() { cluster; }

ec2_production() {
  aws ec2 describe-instances --region "$region" --filters "Name=tag:Projet,Values=microcrm" \
    "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[].Instances[].InstanceId' --output text
}

elk_attached() {
  local app elk
  app=$(aws ec2 describe-vpcs --region "$region" --filters "Name=tag:Projet,Values=$name-eks" --query 'Vpcs[].VpcId' --output text)
  elk=$(aws ec2 describe-instances --region "$region" --filters "Name=tag:Projet,Values=microcrm-elk-$environment" \
    "Name=instance-state-name,Values=pending,running,stopping,stopped" --query 'Reservations[].Instances[].VpcId' --output text)
  [[ -n "$app" && "$app" != None && "$elk" == *"$app"* ]]
}

leftover_volumes() {
  aws ec2 describe-volumes --region "$region" --filters "Name=tag:Projet,Values=$name-eks" \
    --query 'Volumes[].VolumeId' --output text
}

repository_name() { github repo view --json nameWithOwner --jq .nameWithOwner; }

# kubeconfig à part : le contexte courant de la personne qui lance n'est pas modifié.
connect() {
  export KUBECONFIG="$root/logs/production-aws/kubeconfig-$name"
  aws eks update-kubeconfig --region "$region" --name "$name" --alias "$name" >/dev/null
}

# stack <cluster|app> : dossier Terraform et clé de l'état.
stack_dir() { if [[ $1 == cluster ]]; then echo "$root/deploy/terraform/aws-eks"; else echo "$root/deploy/terraform/stacks/aws/eks-application"; fi; }
stack_key() {
  if [[ $1 == cluster ]]; then echo eks.tfstate; else echo eks-app.tfstate; fi
}

stack_init() {
  aws_names
  terraform -chdir="$(stack_dir "$1")" init -input=false -lockfile=readonly -reconfigure \
    -backend-config="bucket=$state_bucket" -backend-config="region=$region" -backend-config="key=$(stack_key "$1")" >/dev/null
}

# tf_stack <cluster|app> <plan|apply|destroy> [options]
tf_stack() {
  local stack=$1 action=$2 variables
  shift 2
  stack_init "$stack"
  if [[ $stack == cluster ]]; then
    variables=(-var "region=$region" -var "name=$name" -var "permissions_boundary_name=$name-limite-eks"
      -var "admin_principal_arn=${EKS_ADMIN_ARN:-}")
  else
    variables=(-var-file="envs/$environment.public.tfvars" -var "kubeconfig_path=$KUBECONFIG" -var "kube_context=$name"
      -var "image_tag=$app_version" -var "public_url=$url")
    if [[ -n "$app_back" ]]; then
      variables+=(-var "image_repository_prefix=ghcr.io/${repository,,}/"
        -var "image_digests={back=\"$app_back\",front=\"$app_front\"}")
    fi
  fi
  log "terraform $action ($stack, détail : $detail)"
  terraform -chdir="$(stack_dir "$stack")" "$action" -no-color -input=false "${variables[@]}" "$@" >>"$detail" 2>&1 || {
    tail -n 30 "$detail"
    fail "terraform $action ($stack)"
  }
}

state_resources() {
  stack_init "$1"
  terraform -chdir="$(stack_dir "$1")" state list | grep -v '^data\.' || true
}

forget_resources() {
  local stack=$1
  shift
  terraform -chdir="$(stack_dir "$stack")" state rm "$@" >>"$detail"
}

# --- Données -------------------------------------------------------------------------------------------------------
db_backup() { BACKUP_DIR=$1 "$root/scripts/deploy/backup.sh" "$namespace"; }
db_restore() { CONFIRM=oui "$root/scripts/deploy/restore.sh" "$1" "$namespace"; }
s3_copy() { aws s3 cp --only-show-errors --sse AES256 "$1" "$2"; }
s3_keys() { aws s3api list-objects-v2 --bucket "$backup_bucket" --query 'Contents[].Key' --output text; }
verify_app() { LOCAL_PORT=18080 "$root/scripts/deploy/verify_deployment.sh" "$namespace"; }

# Copie datée (elle expire) et copie de session (elle reste), relue avant que quiconque détruise le cluster. Les
# données ne restent pas sur la machine qui lance : elles sont personnelles.
save_session() {
  local folder dump copy
  aws_names
  folder=$(mktemp -d)
  copy="s3://$backup_bucket/$session_prefix/derniere.dump"
  db_backup "$folder" || { rm -rf "$folder"; fail "sauvegarde de la base"; }
  dump=$(find "$folder" -name '*.dump' -size +0 | head -n 1)
  [[ -n "$dump" ]] || { rm -rf "$folder"; fail "aucune sauvegarde écrite : rien n'est détruit ni modifié"; }
  if ! { s3_copy "$dump" "s3://$backup_bucket/$name-$(date -u +%Y%m%dT%H%M%SZ).dump" && s3_copy "$dump" "$copy" &&
    s3_copy "$copy" "$folder/relue" && cmp -s "$dump" "$folder/relue"; }; then
    rm -rf "$folder"
    fail "la copie de session relue dans S3 ne correspond pas à la sauvegarde"
  fi
  rm -rf "$folder"
  log "copie de session enregistrée : $copy"
}

restore_session() {
  local keys folder
  aws_names
  keys=$(s3_keys | tr '\t' '\n' | grep -v -e '/echeance$' -e '^None$' || true)
  if grep -qx "$session_prefix/derniere.dump" <<<"$keys"; then
    folder=$(mktemp -d)
    s3_copy "s3://$backup_bucket/$session_prefix/derniere.dump" "$folder/derniere.dump"
    db_restore "$folder/derniere.dump"
    rm -rf "$folder"
  elif [[ -n "$keys" && $environment == production ]]; then
    fail "le seau contient des sauvegardes mais pas de copie de session : en reprendre une avec restore.sh, puis « extend »"
  else
    log "aucune copie de session : la base part de zéro"
  fi
}

upgrade_app() {
  SKIP_BACKUP=1 LOCAL_PORT=18080 "$root/scripts/deploy/deploy.sh" "$environment" "$1" \
    --set "images.repositoryPrefix=ghcr.io/${repository,,}/" --set "images.digests.front=$2" \
    --set "images.digests.back=$3" --set ingress.enabled=false --set "publicUrl=$url"
}

# --- Étapes --------------------------------------------------------------------------------------------------------
cmd_plan() {
  step "Plan du cluster $name (rien n'est créé)"
  credentials
  tf_stack cluster plan
  tail -n 20 "$detail"
}

cmd_start() {
  local version=${1:-} existing pair
  credentials
  if [[ -z "$version" ]]; then version=$(github release view --json tagName --jq .tagName); fi
  [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "version attendue : vX.Y.Z (reçu « $version »)"
  step "EKS $environment : version $version"
  new_deadline >/dev/null # une durée invalide se voit avant de créer quoi que ce soit
  if [[ $environment == production ]]; then
    # Les deux productions partagent l'échéance et la copie de session : jamais les deux à la fois.
    [[ -z "$(ec2_production)" ]] ||
      fail "la production EC2 tourne encore : « scripts/aws/production_aws.sh stop » d'abord"
    check_staging "$version"
  fi
  pair=$(digests "$version")
  read -r app_front app_back <<<"$pair"
  app_version=${version#v}
  repository=$(repository_name)
  existing=$(cluster)
  if [[ -n "$existing" && -n "$(deadline)" ]]; then
    log "session déjà ouverte : sauvegarde, puis mise à niveau avec rollback"
    connect
    save_session
    upgrade_app "$app_version" "$app_front" "$app_back"
  else
    tf_stack cluster apply -auto-approve
    connect
    tf_stack app apply -auto-approve
    restore_session
    verify_app
  fi
  # Écrite en dernier : sans elle, la session n'est pas ouverte et `stop` ne remplace pas la dernière copie.
  write_deadline "$(new_deadline)"
  log "en service. FACTURÉ jusqu'à « EKS_ENV=$environment $root/scripts/aws/eks_aws.sh stop ». Accès :"
  log "  aws eks update-kubeconfig --region $region --name $name"
  log "  kubectl -n $namespace port-forward service/microcrm-front 18080:80   puis $url"
}

cmd_stop() {
  local option=${1:-} existing left resources
  [[ -z "$option" || "$option" == --sans-sauvegarde ]] || fail "option inconnue : $option"
  step "Arrêt d'EKS $environment"
  credentials
  existing=$(cluster)
  if [[ -n "$existing" ]]; then
    ! elk_attached ||
      fail "ELK est dans le réseau du cluster : d'abord « scripts/aws/elk_aws.sh destroy $environment »"
    connect
    if [[ "$option" != --sans-sauvegarde ]]; then
      [[ -n "$(deadline)" ]] ||
        fail "la session ne s'est jamais ouverte : sa base remplacerait la dernière copie. Relancer « start », ou « stop --sans-sauvegarde »"
      save_session
      credentials
    fi
    # L'application d'abord : les volumes EBS sont supprimés par un pilote qui tourne dans le cluster.
    tf_stack app destroy -auto-approve
  else
    log "aucun cluster : destruction de ce qui resterait"
    resources=$(state_resources app)
    # Sans cluster, ces ressources n'existent plus et Terraform ne pourrait pas les détruire.
    # shellcheck disable=SC2086 # une adresse par mot
    [[ -z "$resources" ]] || forget_resources app $resources
  fi
  tf_stack cluster destroy -auto-approve
  clear_deadline
  left=$(leftover_volumes)
  [[ -z "$left" || "$left" == None ]] || fail "volumes restés après la destruction, FACTURÉS : $left"
  log "OK: plus de cluster ni de volume (les sauvegardes restent)"
}

main() {
  local command=${1:-}
  case $command in
    plan | start | stop | expire | abandon | extend | status) ;;
    *)
      echo "Usage: $0 <plan|start [version]|stop [--sans-sauvegarde]|expire|abandon|extend <heures>|status>" >&2
      exit 2
      ;;
  esac
  shift
  check_tools
  open_detail "$command"
  "cmd_$command" "$@"
}

# Rien n'est lancé quand le fichier est sourcé (tests ; staging_eks.sh, qui a son propre main).
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
