#!/usr/bin/env bash
# But: mettre dans le terminal courant des identifiants AWS temporaires, tirés de la session `aws login`. Terraform et
# les outils qui lisent les variables AWS_* les utilisent alors. Aucune valeur n'est affichée ni écrite sur disque.
# Usage: source scripts/aws/env_credentials.sh          rafraîchir les variables
#        source scripts/aws/env_credentials.sh login    ouvrir d'abord une session (si elle a expiré)
# Paramètres: aucun autre. À SOURCER, pas à exécuter : les variables doivent rester dans le terminal.
# Pas de `set -e` ni `set -u` ici, et `return` au lieu de `exit` : ils agiraient sur le terminal de l'appelant.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "À sourcer : source $0" >&2
  exit 1
fi

_env_credentials() {
  local action="${1:-}" exported
  # Des variables périmées passeraient avant la session : elles sont retirées d'abord.
  unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_CREDENTIAL_EXPIRATION
  if [[ "$action" == login ]]; then aws login || return 1; fi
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
eval "unset -f _env_credentials; return $?"
