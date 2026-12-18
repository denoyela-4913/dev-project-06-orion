# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154 # variables partagées avec le script qui charge la bibliothèque : ShellCheck la lit seule
# Ce que les scripts de session AWS ont en commun, que la cible soit une instance EC2 (ec2_staging.sh, ec2_production.sh)
# ou un cluster EKS (eks_aws.sh, staging_eks.sh) : traces, GitHub, empreintes des images, échéance de la session dans S3.
# À inclure avec `.`, pas à exécuter. Rien n'est lancé au chargement (les tests le chargent seul).
# Chaque script qui l'inclut définit avant l'appel : `root` (racine du dépôt), `name` (préfixe des ressources),
# `instance` (la machine ou le cluster, vide si absent), `credentials` et `cmd_stop`. Les commandes expire, abandon,
# extend et status s'en servent : un script qui a un autre `instance` ou `cmd_stop` obtient les siens (bash résout au
# moment de l'appel).
# Les fonctions propres à une cible (Terraform, tunnel, Ansible, kubectl) restent dans le script de cette cible : ainsi
# eks_aws.sh ne charge plus de code d'EC2.

region=eu-north-1
current_step=préparation
journal="" detail=/dev/null # fichiers de traces, ouverts par open_journal ou open_detail
profile=${AWS_PROFILE:-} # profil choisi par la personne qui lance (rôle d'essai, par exemple), s'il y en a un
account="" # lu par aws_names
session_prefix=sessions # dossier du seau pour la copie de session et l'échéance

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

# --- GitHub : délai, nouveaux essais, empreintes des images ---------------------------------------------------------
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

# --- Journaux ------------------------------------------------------------------------------------------------------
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

# La sortie de Terraform (des centaines de lignes) va dans un fichier (ignoré par git), dont tf_logged montre la fin en
# cas d'échec.
open_detail() {
  mkdir -p "$root/logs/production-aws"
  detail="$root/logs/production-aws/$(date -u +%Y%m%dT%H%M%SZ)-$1.terraform.log"
  : >"$detail"
}

# --- Échéance de la session (objet S3, lu aussi par la machine) -----------------------------------------------------
# Noms des ressources permanentes, déduits du compte : ni la CI ni un autre poste n'ont l'état de la partie permanente.
aws_names() {
  if [[ -z "$account" ]]; then account=$(aws sts get-caller-identity --query Account --output text); fi
  backup_bucket="$name-sauvegardes-$account-$region"
  state_bucket="$name-etat-$account-$region"
  alert_topic="arn:aws:sns:$region:$account:$name-alertes"
}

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

# --- Contrôle avant d'ouvrir une session -------------------------------------------------------------------------
# Une version ne va en production que si la répétition sur AWS a réussi (statut staging-aws posé sur son commit).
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

# --- Commandes communes : l'échéance se prolonge, expire ou s'abandonne de la même façon sur toute cible ---------------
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
