#!/usr/bin/env bash
# But: exploiter MicroCRM sur l'instance AWS. Installé sous /usr/local/bin/microcrm par user_data.sh.tftpl.
# Usage (en root sur l'instance, par Session Manager) :
#   microcrm status
#   microcrm backup                        sauvegarde de la base vers S3 (coupure du back le temps de la copie)
#   microcrm list                          sauvegardes disponibles
#   CONFIRM=oui microcrm restore <nom>     remplace les données actuelles par la sauvegarde
#   microcrm deploy <empreinte front> <empreinte back>
#                                          sauvegarde, nouvelle version, retour à la précédente si elle échoue
# Réglages : /etc/microcrm/config (BUCKET, IMAGE_PREFIX) et images.env, écrits à l'installation.
# Paramètres: MICROCRM_ETC (dossier des réglages, défaut /etc/microcrm), MICROCRM_APP (fichiers Compose, défaut
# /opt/microcrm/deploy/compose), MICROCRM_PROJECT (défaut microcrm-production).
set -euo pipefail

etc=${MICROCRM_ETC:-/etc/microcrm}
app=${MICROCRM_APP:-/opt/microcrm/deploy/compose}
project=${MICROCRM_PROJECT:-microcrm-production}
# shellcheck source=/dev/null
. "$etc/config"

usage() { echo "Usage: $0 <status|backup|list|restore <nom>|deploy <front> <back>>" >&2; exit 2; }

compose() {
  docker compose -p "$project" --env-file "$app/env/production.env" --env-file "$etc/images.env" \
    -f "$app/compose.yaml" -f "$app/compose.hardened.yaml" "$@"
}

up() { compose up -d --no-build --wait --wait-timeout 240; }

# Image du back en service : elle contient tar, aucune autre image n'est à télécharger.
back_image() { sed -n 's/^BACK_IMAGE=//p' "$etc/images.env"; }

volume_tar() { docker run --rm -i --user 0 --network none -v "${project}_back-data:/data" --entrypoint sh \
  "$(back_image)" -c "$1"; }

# Variable hors de la fonction : le nettoyage de fin de script la lit encore.
workdir=""
restart_back=""
cleanup() {
  local status=$?
  if [[ -n "$restart_back" ]]; then compose start back >/dev/null || echo "ÉCHEC: back non relancé" >&2; fi
  if [[ -n "$workdir" ]]; then rm -rf "$workdir"; fi
  exit "$status"
}
trap cleanup EXIT

backup() {
  workdir=$(mktemp -d)
  local name
  name="microcrm-$(date -u +%Y%m%dT%H%M%SZ).tar.gz"
  # Back arrêté : HSQLDB sur fichier ne se copie pas de façon sûre en marche. Relancé même si la copie échoue.
  restart_back=oui
  compose stop back >/dev/null
  volume_tar 'tar czf - -C /data .' >"$workdir/$name"
  # `up` attend que le back soit prêt (`start` rendrait la main avant : les requêtes suivantes échoueraient).
  up >/dev/null 2>&1
  restart_back=""
  tar tzf "$workdir/$name" >/dev/null
  aws s3 cp --only-show-errors --sse AES256 "$workdir/$name" "s3://$BUCKET/$name"
  rm -rf "$workdir"
  workdir=""
  echo "Sauvegarde envoyée : $name"
}

restore() {
  local name=$1
  [[ "$name" =~ ^microcrm-[0-9]{8}T[0-9]{6}Z\.tar\.gz$ ]] || { echo "Nom de sauvegarde invalide : $name" >&2; exit 2; }
  [[ "${CONFIRM:-}" = oui ]] || { echo "Les données actuelles seront effacées : relancer avec CONFIRM=oui" >&2; exit 2; }
  workdir=$(mktemp -d)
  # Archive téléchargée et vérifiée AVANT d'effacer quoi que ce soit.
  aws s3 cp --only-show-errors "s3://$BUCKET/$name" "$workdir/$name"
  tar tzf "$workdir/$name" >/dev/null
  restart_back=oui
  compose stop back >/dev/null
  volume_tar 'find /data -mindepth 1 -delete && tar xzf - -C /data' <"$workdir/$name"
  up >/dev/null 2>&1
  restart_back=""
  echo "Restauration terminée : $name"
}

deploy() {
  local front=$1 back=$2 digest
  for digest in "$front" "$back"; do
    [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "Empreinte invalide : $digest" >&2; exit 2; }
  done
  backup
  cp "$etc/images.env" "$etc/images.env.precedent"
  printf 'FRONT_IMAGE=%smicrocrm-front@%s\nBACK_IMAGE=%smicrocrm-back@%s\n' \
    "$IMAGE_PREFIX" "$front" "$IMAGE_PREFIX" "$back" >"$etc/images.env"
  if compose pull --quiet && up; then
    echo "Nouvelle version en service."
  else
    echo "ÉCHEC du déploiement : retour à la version précédente." >&2
    cp "$etc/images.env.precedent" "$etc/images.env"
    up
    # Les données ne sont pas rétablies d'office : si la version ratée a changé le schéma, restaurer la sauvegarde.
    exit 1
  fi
}

[[ $# -ge 1 ]] || usage
case $1 in
  status) compose ps ;;
  backup) backup ;;
  list) aws s3 ls "s3://$BUCKET/" ;;
  restore) [[ $# -eq 2 ]] || usage; restore "$2" ;;
  deploy) [[ $# -eq 3 ]] || usage; deploy "$2" "$3" ;;
  *) usage ;;
esac
