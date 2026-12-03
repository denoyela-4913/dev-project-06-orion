#!/usr/bin/env bash
# But: diagnostiquer l'accès AWS du terminal courant avant d'utiliser Terraform : outils, session, variables, horloge,
# version du fournisseur et droit de créer (essai à blanc : rien n'est créé). Aucun secret n'est affiché.
# Usage: scripts/aws/diag_env.sh       (aucun paramètre ; code 1 si un contrôle échoue)
# Paramètres: AWS_TF_DIR (défaut deploy/terraform/aws). La région est AWS_REGION, sinon le défaut de variables.tf.
set -uo pipefail

[[ $# -eq 0 ]] || { echo "Usage: $0" >&2; exit 2; }
cd "$(dirname "$0")/../.." || exit 1
cd "${AWS_TF_DIR:-deploy/terraform/aws}" || exit 1

ok() {
  local label=$1 detail=$2
  printf '  \033[32m✔\033[0m %-26s %s\n' "$label" "$detail"
  return 0
}
ko() {
  local label=$1 detail=$2
  printf '  \033[31m✘\033[0m %-26s %s\n' "$label" "$detail"
  FAIL=1
  return 0
}
warn() {
  local label=$1 detail=$2
  printf '  \033[33m!\033[0m %-26s %s\n' "$label" "$detail"
  return 0
}
hdr() {
  local title=$1
  printf '\n\033[1m%s\033[0m\n' "$title"
  return 0
}
FAIL=0
STALE=""
CREDS=""
REGION_CFG=""

hdr "Outils"
if command -v aws >/dev/null; then ok "aws cli" "$(aws --version 2>&1 | cut -d' ' -f1)"; else ko "aws cli" "introuvable"; fi
if command -v terraform >/dev/null; then ok "terraform" "$(terraform version | head -1)"; else ko "terraform" "introuvable"; fi

hdr "Configuration AWS"
CFG=~/.aws/config
if [[ -f "$CFG" ]]; then
  if grep -q login_session "$CFG"; then
    ok "méthode de connexion" "aws login (login_session)"
  else
    ok "méthode de connexion" "autre (profil/clés/SSO)"
  fi
  REGION_CFG=$(awk -F'= *' '/^region/{print $2; exit}' "$CFG")
  ok "région du profil" "${REGION_CFG:-non définie}"
else
  ko "$CFG" "absent"
fi

hdr "Variables d'environnement (ce shell)"
for v in AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN; do
  if [[ -n "${!v:-}" ]]; then ok "$v" "définie"; else warn "$v" "absente"; fi
done
for v in AWS_PROFILE AWS_DEFAULT_PROFILE AWS_REGION AWS_DEFAULT_REGION AWS_SHARED_CREDENTIALS_FILE AWS_CONFIG_FILE; do
  if [[ -n "${!v:-}" ]]; then warn "$v" "= ${!v}  (peut prendre le dessus)"; fi
done
if [[ -n "${AWS_CREDENTIAL_EXPIRATION:-}" ]]; then
  exp=$(date -d "$AWS_CREDENTIAL_EXPIRATION" +%s 2>/dev/null)
  now=$(date +%s)
  if [[ -n "$exp" ]] && [[ "$exp" -gt "$now" ]]; then ok "expiration des variables" "dans $(( (exp-now)/60 )) min"
  else
    ko "expiration des variables" "EXPIRÉES ($AWS_CREDENTIAL_EXPIRATION)"
    STALE=1
  fi
fi
hdr "Session AWS"
# Environnement sans variables AWS_* : teste la session aws login elle-même
CLEAN=(env -u AWS_ACCESS_KEY_ID -u AWS_SECRET_ACCESS_KEY -u AWS_SESSION_TOKEN -u AWS_CREDENTIAL_EXPIRATION)
aws_date=$(curl -sI --max-time 5 https://sts.amazonaws.com | awk -F': ' 'tolower($1)=="date"{print $2}')
now=$(date +%s)
# Sans réponse d'AWS, aucun décalage ne peut être mesuré.
skew=0
if [[ -n "$aws_date" ]]; then skew=$((now - $(date -d "$aws_date" +%s 2>/dev/null || echo "$now"))); fi
if [[ "${skew#-}" -gt 60 ]]; then ko "horloge" "décalage de ${skew}s avec AWS -> wsl --shutdown / hwclock -s"; else ok "horloge" "synchronisée avec AWS"; fi
if id=$(aws sts get-caller-identity --query Arn --output text 2>&1); then
  ok "aws sts (shell actuel)" "${id##*:}"
else
  ko "aws sts (shell actuel)" "$(echo "$id" | tail -1 | cut -c1-70)"
fi
if id=$("${CLEAN[@]}" aws sts get-caller-identity --query Arn --output text 2>&1); then
  ok "aws sts (env propre)" "session aws login valide"
else
  ko "aws sts (env propre)" "session aws login expirée -> aws login"
fi
if out=$("${CLEAN[@]}" aws configure export-credentials --format env 2>&1) && echo "$out" | grep -q AWS_ACCESS_KEY_ID; then
  ok "export-credentials" "OK (eval possible)"
  CREDS="$out"
else
  ko "export-credentials" "échec : $(echo "$out" | tail -1 | cut -c1-70)"
fi
if [[ -n "$STALE" ]]; then
  printf '\n  \033[33m→ Variables AWS_* périmées dans ce shell. Elles masquent votre session.\033[0m\n'
  printf '    source scripts/aws/env_credentials.sh         # ajouter « login » si la session a expiré\n'
fi
hdr "Terraform"
LOCKV=$(awk '/hashicorp\/aws/{f=1} f&&/version/{gsub(/[" ]/,"",$3); print $3; exit}' .terraform.lock.hcl 2>/dev/null)
if [[ -n "$LOCKV" ]]; then ok "provider aws (lock)" "$LOCKV"; else warn "provider aws (lock)" "terraform init non fait ?"; fi
# Les fournisseurs antérieurs à la version 6 ne lisent pas la session `aws login` : il leur faut les variables.
if [[ -n "$LOCKV" ]] && [[ "${LOCKV%%.*}" -lt 6 ]] && [[ -z "${AWS_ACCESS_KEY_ID:-}" ]]; then
  warn "provider vs aws login" "provider ancien : source scripts/aws/env_credentials.sh"
fi
REGION_TF=${AWS_REGION:-$(awk '/variable "region"/{f=1} f&&/default/{gsub(/"/,"",$3); print $3; exit}' variables.tf 2>/dev/null)}
ok "région (Terraform)" "${REGION_TF:-?}"
if [[ -n "$REGION_CFG" ]] && [[ -n "$REGION_TF" ]] && [[ "$REGION_CFG" != "$REGION_TF" ]]; then
  warn "région profil != Terraform" "$REGION_CFG vs $REGION_TF (Terraform prime)"
fi
if terraform validate -no-color >/dev/null 2>&1; then ok "terraform validate" "OK"; else ko "terraform validate" "échec (lancer terraform validate)"; fi

hdr "Droits EC2 dans la région de Terraform (dry-run, rien n'est créé)"
if [[ -n "$REGION_TF" ]] && [[ -n "$CREDS" ]]; then
  r=$(eval "$CREDS"; aws ec2 create-security-group --group-name diag-dryrun --description diag --dry-run --region "$REGION_TF" 2>&1)
  if echo "$r" | grep -q DryRunOperation; then ok "CreateSecurityGroup" "autorisé"
  elif echo "$r" | grep -q 'explicit deny'; then ko "CreateSecurityGroup" "REFUSÉ par une SCP dans $REGION_TF"
  else ko "CreateSecurityGroup" "$(echo "$r" | tail -1 | cut -c1-80)"; fi
else
  warn "dry-run" "ignoré (pas de credentials exportables)"
fi

hdr "Verdict"
if [[ "$FAIL" == 0 ]]; then
  printf '  \033[32mTout est bon.\033[0m Si terraform échoue : source scripts/aws/env_credentials.sh\n\n'
else
  printf '  \033[31mProblèmes détectés (✘ ci-dessus).\033[0m Corrigez de haut en bas, puis relancez ce script.\n\n'
fi
exit $FAIL
