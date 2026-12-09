#!/usr/bin/env bash
# But: mettre dans le terminal courant des identifiants AWS temporaires, tirés de la session `aws login`. Terraform et
# les outils qui lisent les variables AWS_* les utilisent alors. Aucune valeur n'est affichée ni écrite sur disque.
# Usage: source scripts/aws/env_credentials.sh          rafraîchir les variables
#        source scripts/aws/env_credentials.sh login    ouvrir d'abord une session (si elle a expiré) et noter l'heure
#        source scripts/aws/env_credentials.sh noter    noter « maintenant » comme heure du dernier `aws login` (si la
#                                                       connexion a été faite à la main, par `aws login` seul)
# L'heure du dernier login est notée dans logs/aws-login.log (dossier ignoré par git, rien n'est envoyé nulle part) :
# une session `aws login` dure au plus 12 heures, et scripts/staging_aws.sh s'y réfère avant un cycle.
# Paramètres: aucun autre. À SOURCER, pas à exécuter : les variables doivent rester dans le terminal.
# Pas de `set -e` ni `set -u` ici, et `return` au lieu de `exit` : ils agiraient sur le terminal de l'appelant.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "À sourcer : source $0" >&2
  exit 1
fi

_login_log="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/logs/aws-login.log"

_note_login() {
  mkdir -p "$(dirname "$_login_log")"
  echo "$(date +%Y-%m-%dT%H:%M:%S%:z) $1" >>"$_login_log"
}

_env_credentials() {
  local action="${1:-}" exported
  # Des variables périmées passeraient avant la session : elles sont retirées d'abord.
  unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_CREDENTIAL_EXPIRATION
  if [[ "$action" == login ]]; then
    aws login || return 1
    _note_login "aws login (scripts/aws/env_credentials.sh)"
  elif [[ "$action" == noter ]]; then
    _note_login "noté à la main"
  fi
  if ! exported=$(aws configure export-credentials --format env); then
    echo "Pas d'identifiants : source scripts/aws/env_credentials.sh login" >&2
    return 1
  fi
  eval "$exported"
  echo "Identifiants AWS temporaires chargés (expiration : ${AWS_CREDENTIAL_EXPIRATION:-inconnue})."
  return 0
}

_env_credentials "${1:-}"
# La fonction ne reste pas dans le terminal ; son code de retour, lui, est rendu.
eval "unset -f _env_credentials _note_login; unset _login_log; return $?"
