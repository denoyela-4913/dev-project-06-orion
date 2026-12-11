#!/usr/bin/env bash
# But: ouvrir et fermer une session de la production AWS éphémère. Les données passent d'une session à la suivante par
# la copie sessions/derniere.dump du seau permanent (deploy/terraform/aws-production-base).
# Fonctionnement: `start` crée la machine (deploy/terraform/aws-production), la configure avec Ansible, restaure la
# dernière session et fixe l'échéance ; pendant une session, il met seulement à niveau (`microcrm deploy`). `stop`
# sauvegarde, puis détruit la machine. Les identifiants, l'accès à l'instance et le tunnel sont ceux de staging_aws.sh.
# Usage (depuis la racine du dépôt, après `aws login`) :
#   scripts/aws/production_aws.sh plan                  montre ce qui serait créé ; ne crée rien
#   scripts/aws/production_aws.sh start [version]       ouvre une session (défaut : la version « Latest »)
#   scripts/aws/production_aws.sh stop                  sauvegarde puis détruit ; --sans-sauvegarde si la session ne
#                                                       s'est jamais ouverte (la dernière copie n'est pas touchée)
#   scripts/aws/production_aws.sh expire                comme stop, seulement si l'échéance est passée
#   scripts/aws/production_aws.sh abandon               après une ouverture ratée : détruit si la session ne s'est
#                                                       jamais ouverte, ne touche à rien sinon
#   scripts/aws/production_aws.sh extend <heures>       reporte l'échéance à maintenant + <heures>
#   scripts/aws/production_aws.sh status                machine et échéance
# La machine est FACTURÉE tant que `stop` n'a pas réussi.
# Paramètres: PRODUCTION_DUREE_HEURES (défaut 24, de 1 à 168) ; SKIP_STAGING_CHECK=1 (depuis un poste seulement) ouvre
# une version sans cycle staging-aws réussi ; AWS_PROFILE.
# Préalables, une fois : aws-production-base appliqué, rôle et plafond de production créés (docs/DEPLOIEMENT_AWS.md).
# shellcheck source=aws/staging_aws.sh
. "$(dirname "${BASH_SOURCE[0]}")/staging_aws.sh"

# --- La production plutôt que le staging ----------------------------------------------------------------------------
name=microcrm
port=4443
url="https://localhost:$port"
tf_dir="$root/deploy/terraform/aws-production"
account="" # lu par aws_names
session_prefix=sessions # dossier du seau pour la copie de session et l'échéance (eks_aws.sh en change en staging)

# Noms des ressources permanentes, déduits du compte : ni la CI ni un autre poste n'ont l'état de la partie permanente.
aws_names() {
  if [[ -z "$account" ]]; then account=$(aws sts get-caller-identity --query Account --output text); fi
  backup_bucket="${bucket_prefix:-$name}-sauvegardes-$account-$region"
  state_bucket="${bucket_prefix:-$name}-etat-$account-$region"
  alert_topic="arn:aws:sns:$region:$account:$name-alertes"
}

tf_init() {
  aws_names
  terraform -chdir="$tf_dir" init -input=false -lockfile=readonly -reconfigure \
    -backend-config="bucket=$state_bucket" -backend-config="region=$region" >/dev/null
}

tf() {
  local action=$1
  shift
  aws_names
  terraform -chdir="$tf_dir" "$action" -no-color -input=false -var "region=$region" \
    -var "backup_bucket=$backup_bucket" -var "alert_topic_arn=$alert_topic" \
    -var "permissions_boundary_name=$name-limite-instance" "$@"
}

tf_output() { terraform -chdir="$tf_dir" output -raw "$1"; }

# La machine est cherchée chez AWS, pas dans l'état : la réponse vaut même après un échec à mi-chemin. Vide : aucune.
instance() {
  aws ec2 describe-instances --region "$region" --filters "Name=tag:Projet,Values=$name" \
    "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[].Instances[].InstanceId' --output text
}

instance_id() {
  local id
  id=$(instance)
  [[ -n "$id" && "$id" != None ]] || fail "aucune machine de production : lancer « $0 start »"
  echo "$id"
}

configure() {
  log "configuration de la machine par Ansible (détail ci-dessous)"
  TF_DIR="$tf_dir" IMAGE_PREFIX="ghcr.io/${repository,,}/" "$root/scripts/aws/configure_app.sh" "$1" "$2" ||
    fail "Ansible n'a pas pu configurer la machine"
}

# --- Échéance de la session (objet S3, lu aussi par la machine) -----------------------------------------------------
deadline() {
  aws_names
  aws s3 cp --only-show-errors "s3://$backup_bucket/$session_prefix/echeance" - 2>/dev/null || true
}

write_deadline() {
  aws_names
  echo "$1" | aws s3 cp --only-show-errors --sse AES256 - "s3://$backup_bucket/$session_prefix/echeance"
  log "fin de session prévue : $(date -d "@$1" '+%Y-%m-%d %H:%M %Z')"
}

clear_deadline() {
  aws_names
  aws s3 rm --only-show-errors "s3://$backup_bucket/$session_prefix/echeance"
}

duration_hours() {
  local hours=${1:-${PRODUCTION_DUREE_HEURES:-24}}
  if [[ ! "$hours" =~ ^[0-9]{1,3}$ ]] || ((10#$hours < 1 || 10#$hours > 168)); then
    fail "durée invalide : « $hours » (1 à 168 h)"
  fi
  echo "$((10#$hours))"
}

new_deadline() {
  local hours
  # `|| exit` : `set -e` n'agit pas à l'intérieur d'une substitution de commande.
  hours=$(duration_hours "${1:-}") || exit 1
  echo "$(($(date +%s) + hours * 3600))"
}

# --- Contrôles -----------------------------------------------------------------------------------------------------
# ELK placé dans le réseau de la production (elk_aws.sh --application) : ses règles empêchent de supprimer ce réseau.
elk_attached() {
  local app elk
  app=$(aws ec2 describe-vpcs --region "$region" --filters "Name=tag:Projet,Values=$name" --query 'Vpcs[].VpcId' --output text)
  elk=$(aws ec2 describe-instances --region "$region" --filters "Name=tag:Projet,Values=$name-elk-production" \
    "Name=instance-state-name,Values=pending,running,stopping,stopped" --query 'Reservations[].Instances[].VpcId' --output text)
  [[ -n "$app" && "$app" != None && "$elk" == *"$app"* ]]
}

# Une version ne va en production que si staging_aws.sh a réussi à l'installer (statut posé sur son commit).
check_staging() {
  local version=$1 state_of_version
  if [[ "${SKIP_STAGING_CHECK:-}" == 1 && -z "${GITHUB_ACTIONS:-}" ]]; then
    log "ATTENTION : contrôle du staging AWS levé (SKIP_STAGING_CHECK=1)"
    return 0
  fi
  state_of_version=$(github api "repos/{owner}/{repo}/commits/$version/statuses" \
    --jq '[.[] | select(.context == "staging-aws")][0].state // ""') || fail "statut de $version illisible"
  [[ "$state_of_version" == success ]] ||
    fail "$version n'a pas réussi le staging-aws : « gh workflow run staging-aws.yml -f to_version=$version », puis relancer"
}

nothing_left() {
  local left
  left=$(instance)
  [[ -z "$left" || "$left" == None ]] || fail "la machine existe toujours : $left"
  left=$(terraform -chdir="$tf_dir" state list | grep -v '^\(module\.app\.\)\?data\.' || true)
  [[ -z "$left" ]] || fail "il reste des ressources : $left"
  log "OK: plus aucune ressource de la pile jetable (les sauvegardes restent)"
}

# --- Étapes ---------------------------------------------------------------------------------------------------------
cmd_plan() {
  step "Plan de la production (rien n'est créé)"
  credentials
  tf_init
  tf plan
}

cmd_start() {
  local version=${1:-} machine pair
  credentials
  if [[ -z "$version" ]]; then version=$(github release view --json tagName --jq .tagName); fi
  [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "version attendue : vX.Y.Z (reçu « $version »)"
  step "Production AWS : version $version"
  new_deadline >/dev/null # une durée invalide se voit avant de créer quoi que ce soit
  check_staging "$version"
  pair=$(digests "$version")
  read -r to_front to_back <<<"$pair"
  repository=$(github repo view --json nameWithOwner --jq .nameWithOwner)
  machine=$(instance)
  if [[ -n "$machine" && "$machine" != None && -n "$(deadline)" ]]; then
    log "session déjà ouverte : mise à niveau, avec sauvegarde et retour arrière"
    remote "microcrm deploy $to_front $to_back"
  else
    tf_init
    tf_logged apply -auto-approve
    wait_for_instance
    configure "$to_front" "$to_back"
    remote "microcrm restore-session"
  fi
  credentials
  check_images "$to_front" "$to_back"
  open_tunnel
  smoke
  close_tunnel
  # Écrite en dernier : sans elle, la session n'est pas ouverte et `stop` ne remplace pas la dernière copie.
  write_deadline "$(new_deadline)"
  log "production en service. FACTURÉE jusqu'à « $0 stop ». Accès :"
  log "  aws ssm start-session --region $region --target $(instance) --document-name AWS-StartPortForwardingSession --parameters portNumber=443,localPortNumber=$port"
  log "  puis $url"
}

cmd_stop() {
  local option=${1:-} machine
  [[ -z "$option" || "$option" == --sans-sauvegarde ]] || fail "option inconnue : $option"
  step "Arrêt de la production AWS"
  credentials
  machine=$(instance)
  if [[ -n "$machine" && "$machine" != None ]]; then
    ! elk_attached ||
      fail "ELK est dans le réseau de la production : d'abord « scripts/aws/elk_aws.sh report production » puis « scripts/aws/elk_aws.sh destroy production »"
    if [[ "$option" != --sans-sauvegarde ]]; then
      [[ -n "$(deadline)" ]] ||
        fail "la session ne s'est jamais ouverte : sa base remplacerait la dernière copie. Relancer « start », ou « stop --sans-sauvegarde »"
      # Un échec arrête tout ici : la machine reste (facturée) plutôt que de perdre les données.
      remote "microcrm save-session"
      credentials
    fi
  else
    log "aucune machine : destruction de ce qui resterait"
  fi
  tf_init
  tf_logged destroy -auto-approve
  clear_deadline
  nothing_left
}

cmd_expire() {
  local machine end
  credentials
  machine=$(instance)
  if [[ -z "$machine" || "$machine" == None ]]; then
    log "aucune machine de production"
    return 0
  fi
  end=$(deadline)
  [[ "$end" =~ ^[0-9]+$ ]] || fail "machine de production sans échéance lisible : « $0 status », puis start ou stop"
  if (($(date +%s) < end)); then
    log "session ouverte jusqu'au $(date -d "@$end" '+%Y-%m-%d %H:%M %Z') : rien à faire"
    return 0
  fi
  cmd_stop
}

cmd_abandon() {
  credentials
  if [[ -n "$(deadline)" ]]; then
    log "session ouverte : la machine est conservée (« $0 stop » pour l'arrêter)"
    return 0
  fi
  cmd_stop --sans-sauvegarde
}

cmd_extend() {
  local end
  end=$(new_deadline "${1:?usage : extend <heures>}") || exit 1
  credentials
  [[ -n "$(deadline)" ]] || fail "aucune session ouverte"
  write_deadline "$end"
}

cmd_status() {
  local machine end
  credentials
  machine=$(instance)
  end=$(deadline)
  if [[ -z "$machine" || "$machine" == None ]]; then machine=aucune; fi
  log "machine : $machine"
  if [[ "$end" =~ ^[0-9]+$ ]]; then log "échéance : $(date -d "@$end" '+%Y-%m-%d %H:%M %Z')"; else log "échéance : aucune"; fi
}

# La sortie de Terraform (des centaines de lignes) va dans un fichier (ignoré par git), dont tf_logged montre la fin en
# cas d'échec.
open_detail() {
  mkdir -p "$root/logs/production-aws"
  detail="$root/logs/production-aws/$(date -u +%Y%m%dT%H%M%SZ)-$1.terraform.log"
  : >"$detail"
}

production_main() {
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
  trap close_tunnel EXIT
  "cmd_$command" "$@"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then production_main "$@"; fi
