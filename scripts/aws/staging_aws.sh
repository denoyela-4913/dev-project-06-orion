#!/usr/bin/env bash
# But: répéter sur AWS, dans un staging jetable, le passage en production : installer la version actuellement en
# production, y écrire une donnée, la mettre à niveau avec `microcrm deploy`, vérifier que tout répond et que la
# donnée est toujours là, puis tout détruire.
# Usage (depuis la racine du dépôt, après `aws login`) :
#   scripts/aws/staging_aws.sh all       tout le cycle ; détruit à la fin, même après un échec (KEEP=1 pour garder)
#   scripts/aws/staging_aws.sh plan      montre ce qui serait créé ; ne crée rien
#   scripts/aws/staging_aws.sh create    crée le staging avec la version de départ
#   scripts/aws/staging_aws.sh test      test de santé à travers un tunnel
#   scripts/aws/staging_aws.sh upgrade   écrit une donnée, met à niveau, vérifie les images, reteste et la donnée
#   scripts/aws/staging_aws.sh destroy   détruit tout et vérifie qu'il ne reste rien
# L'instance est FACTURÉE tant que `destroy` n'a pas réussi.
# Paramètres: FROM_VERSION (défaut : la version « Latest » des releases), TO_VERSION (défaut : la release la plus
# récente, pré-version comprise), ALERT_EMAIL (sinon : alert_email de deploy/terraform/aws/terraform.tfvars),
# AWS_PROFILE.
# Terraform crée les ressources, Ansible configure la machine (scripts/aws/configure_app.sh).
# Prérequis: aws (avec session-manager-plugin), terraform, gh connecté, curl, Ansible (scripts/aws/install_ansible.sh).
# En CI (GitHub Actions), les identifiants viennent du rôle OIDC : voir .github/workflows/staging-aws.yml.
# Séparation d'avec la production : autre nom de ressources, autre fichier d'état, autre port de tunnel.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
tf_dir="$root/deploy/terraform/aws"
name=microcrm-staging
region=eu-north-1
port=4444 # 4443 est pris par le tunnel de production et par le Compose staging du poste
state="$tf_dir/staging.tfstate" # ignoré par git (*.tfstate) ; sans lui, Terraform ne sait plus quoi détruire
url="https://localhost:$port"
tunnel_pid=""
from="" to="" from_front="" from_back="" to_front="" to_back="" repository="" # remplis par resolve_versions
current_step=préparation
journal="" detail=/dev/null # fichiers de traces, ouverts par open_journal
profile=${AWS_PROFILE:-} # profil choisi par la personne qui lance (rôle d'essai, par exemple), s'il y en a un
login_max_hours=${LOGIN_MAX_HOURS:-12} # durée maximale d'une session `aws login`
cycle_minutes=45 # marge pour un cycle complet (environ 30 minutes), à ne pas entamer

# --- Traces --------------------------------------------------------------------------------------------------------
log() { echo "[$(date +%H:%M:%S)] $*"; }
step() {
  current_step=$*
  echo
  log "=== $* ==="
}
fail() {
  log "ÉCHEC: $*" >&2
  exit 1
}

# --- Préparation ---------------------------------------------------------------------------------------------------
# Les identifiants de `aws login` durent 15 minutes : ils sont rechargés avant chaque étape. Le script d'aide retire
# aussi les variables AWS_* périmées, qui passeraient avant la session.
credentials() {
  # Dans GitHub Actions, les variables AWS_* viennent de l'étape OIDC (aws-actions/configure-aws-credentials) : il n'y a
  # ni session `aws login` ni cache à lire, et les retirer couperait l'accès. Leur durée (AWS_ROLE_SESSION_SECONDS du
  # workflow) couvre le cycle entier ; la vérification ci-dessous la contrôle à chaque étape.
  if [[ -z "${GITHUB_ACTIONS:-}" ]]; then
    # Le profil ne sert qu'à obtenir les identifiants : laissé dans l'environnement, Terraform et Ansible le reprendraient
    # à la place des identifiants chargés, et Terraform ne sait pas prendre un rôle depuis une session `aws login`.
    if [[ -n "$profile" ]]; then export AWS_PROFILE=$profile; fi
    # shellcheck source=aws/env_credentials.sh
    . "$root/scripts/aws/env_credentials.sh" >/dev/null || fail "identifiants AWS : lancer aws login"
    unset AWS_PROFILE
  fi
  # Des identifiants chargés mais périmés ne se voient qu'à l'usage : mieux vaut l'apprendre ici que dans Terraform.
  aws sts get-caller-identity >/dev/null 2>&1 ||
    fail "identifiants AWS refusés (session ou jeton expirés ?) : refaire aws login, ou relancer le workflow. Un staging éventuel reste FACTURÉ tant que « $0 destroy » n'a pas réussi"
}

# login_time : heure du dernier `aws login` (secondes depuis 1970), vide si le cache est illisible. Elle vient du champ
# « iat » (heure d'émission) du jeton d'identité du cache, qui ne change qu'à un nouveau login. La date du fichier, elle,
# change à chaque renouvellement du jeton (toutes les 15 minutes) et ne dit rien du login.
login_time() {
  python3 -c '
import base64, glob, json, os
files = sorted(glob.glob(os.path.expanduser("~/.aws/login/cache/*.json")), key=os.path.getmtime)
part = json.load(open(files[-1]))["idToken"].split(".")[1]
print(json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))["iat"])
' 2>/dev/null || true
}

# Avant de CRÉER quoi que ce soit : une session qui expire en cours de cycle laisse des ressources sans pouvoir les
# détruire. Pas appelée pour `destroy`, qui doit toujours être tenté.
check_session() {
  local last age_minutes limit_minutes=$((login_max_hours * 60 - cycle_minutes))
  credentials
  # Pas de session `aws login` en CI : le jeton OIDC est neuf à chaque lancement du workflow.
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    log "identifiants AWS de la CI (rôle pris par OIDC, jeton neuf à ce lancement)"
    return 0
  fi
  log "jeton AWS valable jusqu'à : ${AWS_CREDENTIAL_EXPIRATION:-inconnu} (renouvelé tant que la session vit)"
  last=$(login_time)
  if [[ -z "$last" ]]; then
    log "ATTENTION : heure du dernier aws login illisible dans le cache (une session dure au plus ${login_max_hours} h)"
    return 0
  fi
  age_minutes=$((($(date +%s) - last) / 60))
  log "dernier aws login : $(date -d "@$last" +%Y-%m-%dT%H:%M:%S%:z) (il y a $((age_minutes / 60)) h $((age_minutes % 60)) min ; une session dure au plus ${login_max_hours} h)"
  if ((age_minutes >= limit_minutes)); then
    fail "session trop ancienne pour un cycle complet : refaire aws login"
  fi
}

check_tools() {
  local tool
  for tool in aws terraform gh curl session-manager-plugin; do
    command -v "$tool" >/dev/null || fail "outil absent : $tool"
  done
}

# github <arguments de gh> : délai et nouveaux essais. Sans eux, une connexion coupée a bloqué un cycle 16 minutes,
# instance allumée.
github() {
  local attempt answer
  for attempt in 1 2 3; do
    if answer=$(timeout 30 gh "$@"); then
      echo "$answer"
      return 0
    fi
    log "GitHub ne répond pas (essai $attempt/3)" >&2
    sleep 5
  done
  return 1
}

# Les empreintes sont celles que la CI a jointes à la release : on déploie exactement ce qui a été testé.
# digests <version> : écrit « <empreinte front> <empreinte back> ».
digests() {
  local content front back
  content=$(github release download "$1" --pattern images-digests.env -O -) || fail "pas d'empreintes pour la version $1"
  front=$(sed -n 's/^front=//p' <<<"$content")
  back=$(sed -n 's/^back=//p' <<<"$content")
  [[ "$front" == sha256:* && "$back" == sha256:* ]] || fail "empreintes illisibles pour la version $1"
  echo "$front $back"
}

# Tout ce que GitHub doit fournir est lu en une fois, avant de créer quoi que ce soit : le cycle n'en dépend plus ensuite.
resolve_versions() {
  local pair
  if [[ -n "$repository" ]]; then return 0; fi
  from=${FROM_VERSION:-$(github release view --json tagName --jq .tagName)}
  to=${TO_VERSION:-$(github release list --limit 1 --json tagName --jq '.[0].tagName')}
  log "version de départ : $from ; version à valider : $to"
  if [[ "$from" == "$to" ]]; then log "ATTENTION : les deux versions sont identiques, la mise à niveau ne prouve rien"; fi
  # En deux temps : dans `<<<"$(...)"`, un échec de `digests` passerait inaperçu.
  pair=$(digests "$from")
  read -r from_front from_back <<<"$pair"
  pair=$(digests "$to")
  read -r to_front to_back <<<"$pair"
  repository=$(github repo view --json nameWithOwner --jq .nameWithOwner)
}

# --- Un seul staging à la fois ------------------------------------------------------------------------------------
# Le poste et la CI utilisent les mêmes noms de ressources, avec chacun leur état Terraform. Un second staging échouerait
# en partie, et sa destruction pourrait supprimer des ressources du premier (rubrique SNS, alarmes : « recréées » sans
# erreur). Refusé avant de créer quoi que ce soit. Reste une fenêtre de quelques secondes si les deux démarrent ensemble.
check_no_other_staging() {
  local found runs
  # Notre propre staging (reprise de `create` après un échec ou KEEP=1) : l'état le connaît.
  if [[ -f "$state" ]] && terraform -chdir="$tf_dir" state list -state="$state" 2>/dev/null | grep -qv '^data\.'; then
    return 0
  fi
  # En CI, le verrou `concurrency` du workflow sépare les cycles, et le lancement en cours est le nôtre.
  if [[ -z "${GITHUB_ACTIONS:-}" ]]; then
    runs=$(github run list --workflow staging-aws.yml --status in_progress --json databaseId,event \
      --jq '.[] | select(.event != "pull_request") | .databaseId') || fail "GitHub injoignable : impossible de savoir si la CI utilise le staging"
    [[ -z "$runs" ]] || fail "un cycle staging-aws tourne en CI (lancement $runs) : attendre sa fin"
  fi
  # Le réseau est créé en premier : il signale un staging même à peine commencé.
  found=$(aws ec2 describe-vpcs --region "$region" --filters "Name=tag:Projet,Values=$name" \
    --query 'Vpcs[].VpcId' --output text) || fail "impossible de lire les réseaux AWS"
  [[ -z "$found" ]] || fail "un staging existe déjà, créé ailleurs (réseau $found) : le détruire là où il a été créé"
}

# --- Terraform -----------------------------------------------------------------------------------------------------
check_alert_email() {
  [[ -n "${ALERT_EMAIL:-}" || -f "$tf_dir/terraform.tfvars" ]] ||
    fail "adresse des alertes absente : définir ALERT_EMAIL ou deploy/terraform/aws/terraform.tfvars"
}

# tf <plan|apply|destroy> : mêmes variables pour les trois. Elles l'emportent sur terraform.tfvars (production).
# La version à installer n'est pas une affaire de Terraform : elle est donnée à Ansible.
tf() {
  local action=$1
  shift
  if [[ -n "${ALERT_EMAIL:-}" ]]; then export TF_VAR_alert_email=$ALERT_EMAIL; fi
  # La destruction ne doit dépendre de rien d'extérieur à AWS : Terraform exige l'adresse mais ne s'en sert pas pour
  # détruire.
  if [[ "$action" == destroy && ! -f "$tf_dir/terraform.tfvars" ]]; then
    export TF_VAR_alert_email=${ALERT_EMAIL:-aucune@example.net}
  fi
  terraform -chdir="$tf_dir" "$action" -no-color -input=false -state="$state" \
    -var "name=$name" -var "region=$region" -var "tunnel_port=$port" \
    -var "permissions_boundary_name=$name-limite-instance" "$@"
}

# La sortie de Terraform (des centaines de lignes) va dans un second fichier : le journal reste relisible.
tf_logged() {
  log "terraform $1 (détail : $detail)"
  tf "$@" >>"$detail" 2>&1 || {
    tail -n 30 "$detail"
    fail "terraform $1"
  }
  grep -E '^(Apply|Destroy) complete' "$detail" | tail -n 1 || true
}

tf_init() { terraform -chdir="$tf_dir" init -input=false -lockfile=readonly >/dev/null; }

tf_output() { terraform -chdir="$tf_dir" output -state="$state" -raw "$1"; }

instance_id() {
  [[ -f "$state" ]] || fail "aucun staging : lancer d'abord « $0 create »"
  tf_output instance_id
}

# configure <empreinte front> <empreinte back> : installe la machine avec Ansible, à partir des fichiers du dépôt.
configure() {
  log "configuration de la machine par Ansible (détail ci-dessous)"
  TF_STATE="$state" IMAGE_PREFIX="ghcr.io/${repository,,}/" "$root/scripts/aws/configure_app.sh" "$1" "$2" ||
    fail "Ansible n'a pas pu configurer la machine"
}

# --- Accès à l'instance (Session Manager : aucun port ouvert) -------------------------------------------------------
# remote <commande> : l'exécute en root sur l'instance, affiche sa sortie, échoue si elle échoue.
remote() {
  local instance command_id status
  instance=$(instance_id)
  log "sur l'instance : $1"
  command_id=$(aws ssm send-command --region "$region" --instance-ids "$instance" \
    --document-name AWS-RunShellScript --parameters "commands=[\"$1\"]" --query Command.CommandId --output text)
  while true; do
    sleep 5
    # Juste après l'envoi, l'invocation n'existe pas encore : l'erreur est attendue.
    status=$(aws ssm get-command-invocation --region "$region" --instance-id "$instance" --command-id "$command_id" \
      --query Status --output text 2>/dev/null) || continue
    case $status in
      Pending | InProgress | Delayed) ;;
      *) break ;;
    esac
  done
  aws ssm get-command-invocation --region "$region" --instance-id "$instance" --command-id "$command_id" \
    --query '[StandardOutputContent, StandardErrorContent]' --output text
  [[ "$status" == Success ]] || fail "commande terminée avec l'état $status"
}

wait_for_instance() {
  local instance attempt ping
  instance=$(instance_id)
  log "attente de Session Manager sur $instance"
  for attempt in $(seq 1 40); do
    ping=$(aws ssm describe-instance-information --region "$region" --filters "Key=InstanceIds,Values=$instance" \
      --query 'InstanceInformationList[0].PingStatus' --output text)
    if [[ "$ping" == Online ]]; then return 0; fi
    sleep 10
  done
  fail "l'instance ne répond pas à Session Manager (essai $attempt)"
}

open_tunnel() {
  local instance attempt
  instance=$(instance_id)
  log "ouverture du tunnel $url"
  # `setsid` : la commande et son greffon forment un groupe, arrêté d'un coup par close_tunnel.
  setsid aws ssm start-session --region "$region" --target "$instance" \
    --document-name AWS-StartPortForwardingSession --parameters "portNumber=443,localPortNumber=$port" >/dev/null &
  tunnel_pid=$!
  for attempt in $(seq 1 30); do
    if tunnel_curl --max-time 2 -o /dev/null "$url/healthz"; then return 0; fi
    sleep 2
  done
  fail "le tunnel ne répond pas (essai $attempt)"
}

close_tunnel() {
  if [[ -n "$tunnel_pid" ]]; then
    kill -- "-$tunnel_pid" 2>/dev/null || true
    tunnel_pid=""
  fi
}

# Le certificat du staging vient de l'autorité interne de Caddy (comme en local), et le tunnel Session Manager est déjà
# authentifié par AWS : valider ce certificat n'apporterait rien. Seul endroit du script où c'est désactivé.
tunnel_curl() { curl --silent --insecure "$@"; } # NOSONAR : raison ci-dessus

smoke() { SMOKE_INSECURE=1 "$root/scripts/deploy/smoke_test.sh" "$url"; }

# check_images <empreinte front> <empreinte back> : les conteneurs EN MARCHE doivent venir de ces images. Le test de
# santé ne dit pas quelle version répond : sans ce contrôle, rien ne prouve que la mise à niveau a eu lieu.
check_images() {
  local report service digest missing=""
  log "contrôle des images en service"
  report=$(mktemp)
  # `| tee` et non `$(remote …)` : les traces restent visibles et `set -e` reste actif dans `remote`.
  remote "docker inspect --format {{.Config.Image}} \$(docker ps -q --filter label=com.docker.compose.project=microcrm-production)" |
    tee "$report"
  for service in front back; do
    if [[ $service == front ]]; then digest=$1; else digest=$2; fi
    grep -qF "microcrm-$service@$digest" "$report" || missing="$missing $service"
  done
  rm -f "$report"
  [[ -z "$missing" ]] || fail "image différente de la version attendue pour :$missing"
  log "OK: le front et le back tournent avec les empreintes attendues"
}

# --- Étapes --------------------------------------------------------------------------------------------------------
cmd_plan() {
  step "Plan du staging (rien n'est créé)"
  check_alert_email
  check_session
  resolve_versions
  tf_init
  tf plan
}

cmd_create() {
  step "Création du staging AWS avec la version de départ"
  check_alert_email
  check_session
  check_no_other_staging
  resolve_versions
  tf_init
  tf_logged apply -auto-approve
  log "ressources créées :"
  terraform -chdir="$tf_dir" state list -state="$state" | grep -v '^data\.' | sed 's/^/    /'
  wait_for_instance
  configure "$from_front" "$from_back"
  remote "microcrm status"
}

cmd_test() {
  step "Test de santé du staging"
  credentials
  open_tunnel
  smoke
  close_tunnel
}

cmd_upgrade() {
  local marker persons
  step "Mise à niveau, comme en production"
  credentials
  resolve_versions
  open_tunnel
  # Une donnée écrite avant la mise à niveau doit exister après : c'est ce qu'une installation neuve ne prouve pas.
  marker="repetition-$(date +%s)@example.net"
  log "écriture d'une donnée témoin : $marker"
  tunnel_curl --show-error --fail -H "Origin: $url" -H 'Content-Type: application/json' \
    -d "{\"firstName\":\"Repetition\",\"lastName\":\"Staging\",\"email\":\"$marker\"}" "$url/api/persons" >/dev/null
  close_tunnel
  remote "microcrm deploy $to_front $to_back"
  credentials
  check_images "$to_front" "$to_back"
  open_tunnel
  smoke
  log "recherche de la donnée témoin"
  persons=$(tunnel_curl --show-error --fail "$url/api/persons?size=1000")
  grep -qF "$marker" <<<"$persons" || fail "la donnée témoin a disparu pendant la mise à niveau"
  log "OK: la donnée témoin est toujours là"
  close_tunnel
}

# Le compartiment des sauvegardes est versionné et bloque la suppression tant qu'il n'est pas vide (voulu en
# production). Ici les données sont jetables ; le nom est contrôlé avant d'effacer quoi que ce soit.
empty_bucket() {
  local bucket=$1 count
  [[ "$bucket" == "$name"-sauvegardes-* ]] || fail "refus de vider un compartiment hors du staging : $bucket"
  log "vidage du compartiment des sauvegardes du staging"
  while true; do
    count=$(aws s3api list-object-versions --bucket "$bucket" --no-paginate \
      --query 'length([Versions, DeleteMarkers][])' --output text)
    if [[ "$count" == 0 ]]; then return 0; fi
    aws s3api delete-objects --bucket "$bucket" --delete "$(aws s3api list-object-versions --bucket "$bucket" \
      --no-paginate --query '{Objects: [Versions, DeleteMarkers][].{Key: Key, VersionId: VersionId}}' \
      --output json)" >/dev/null
  done
}

cmd_destroy() {
  local bucket left instances volumes
  step "Destruction du staging"
  close_tunnel
  credentials
  if [[ ! -f "$state" ]]; then
    log "aucun état Terraform : rien à détruire par ce script"
  else
    tf_init
    log "ressources à détruire :"
    terraform -chdir="$tf_dir" state list -state="$state" | grep -v '^data\.' | sed 's/^/    /' || true
    bucket=$(tf_output backup_bucket 2>/dev/null) || bucket=""
    if [[ -n "$bucket" ]] && aws s3api head-bucket --bucket "$bucket" >/dev/null 2>&1; then empty_bucket "$bucket"; fi
    tf_logged destroy -auto-approve
  fi

  log "contrôle : ce qui reste chez AWS"
  left=$(terraform -chdir="$tf_dir" state list -state="$state" 2>/dev/null | grep -v '^data\.' || true)
  instances=$(aws ec2 describe-instances --region "$region" --filters "Name=tag:Projet,Values=$name" \
    "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[].Instances[].InstanceId' --output text)
  volumes=$(aws ec2 describe-volumes --region "$region" --filters "Name=status,Values=available" \
    --query 'Volumes[].VolumeId' --output text)
  [[ -z "$left$instances" ]] || fail "il reste des ressources : $left $instances"
  if [[ -n "$volumes" ]]; then log "ATTENTION : disques non rattachés dans la région, à examiner : $volumes"; fi
  log "OK: plus aucune ressource du staging"
}

# Statut posé sur le commit de la version : production_aws.sh n'ouvre que les versions qui l'ont.
record_success() {
  local sha
  if ! sha=$(github api "repos/{owner}/{repo}/commits/$to" --jq .sha) ||
    ! github api -X POST "repos/{owner}/{repo}/statuses/$sha" -f state=success -f context=staging-aws \
      -f "description=installée puis mise à niveau depuis $from sur AWS" >/dev/null; then
    log "ATTENTION : statut staging-aws de $to non enregistré, la production le refusera"
  fi
}

# Fin du cycle complet : détruit même après un échec ou Ctrl+C, sauf demande contraire.
end_of_cycle() {
  local status=$? destroyed failed_step=$current_step
  trap - EXIT
  trap '' INT TERM # un second Ctrl+C ne doit pas couper la destruction
  close_tunnel
  if [[ "${KEEP:-0}" == 1 ]]; then
    log "KEEP=1 : le staging reste en place et il est FACTURÉ. Pour l'arrêter : $0 destroy"
  else
    # Pas de `cmd_destroy || …` : `set -e` serait désactivé dans toute la destruction.
    set +e
    (
      set -e
      cmd_destroy
    )
    destroyed=$?
    set -e
    if [[ $destroyed -ne 0 ]]; then status=1; fi
  fi
  if [[ $status -eq 0 ]]; then
    log "RÉSULTAT : réussi, $from puis $to"
    record_success
  else
    log "RÉSULTAT : ÉCHEC pendant « $failed_step » (voir les traces ci-dessus)"
  fi
  log "journal : $journal"
  exit "$status"
}

cmd_all() {
  # Avant le piège de fin : un refus ne doit rien détruire.
  credentials
  check_no_other_staging
  trap end_of_cycle EXIT
  # Sans code d'erreur explicite, un cycle interrompu serait annoncé « réussi ».
  trap 'exit 130' INT
  trap 'exit 143' TERM
  cmd_create
  cmd_test
  cmd_upgrade
}

# Tout ce qui s'affiche est gardé dans un journal (dossier ignoré par git), numéro de compte AWS masqué.
open_journal() {
  local base
  mkdir -p "$root/logs/staging-aws"
  base="$root/logs/staging-aws/$(date -u +%Y%m%dT%H%M%SZ)-$1"
  journal="$base.log"
  detail="$base.terraform.log"
  # `trap '' INT` sur CHACUN des deux : au Ctrl+C, l'écriture du journal doit survivre, sinon la destruction qui suit
  # meurt avec elle (tube cassé) et l'instance reste facturée.
  exec > >(
    (
      trap '' INT TERM
      exec sed -u -E 's/\b[0-9]{12}\b/<compte>/g'
    ) | (
      trap '' INT TERM
      exec tee -a "$journal"
    )
  ) 2>&1
  log "journal : $journal"
}

main() {
  local command=${1:-}
  case $command in
    all | plan | create | test | upgrade | destroy) ;;
    *)
      echo "Usage: $0 <all|plan|create|test|upgrade|destroy>" >&2
      exit 2
      ;;
  esac
  check_tools
  open_journal "$command"
  trap close_tunnel EXIT
  "cmd_$command"
}

# Rien n'est lancé quand le fichier est sourcé (tests : scripts/tests/test_staging_aws.py).
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
