#!/usr/bin/env bash
# But: restaurer les données du back d'une release à partir d'une sauvegarde de scripts/deploy/backup.sh.
# Fonctionnement: arrête le back, REMPLACE les données par celles de la sauvegarde (`pg_restore --clean` pour un fichier
# `.dump`, contenu du volume pour une archive HSQLDB), relance le back.
# Usage: scripts/deploy/restore.sh <archive.tar.gz> <espace de noms> [release]
# Paramètres: CONFIRM=oui est exigé, car les données actuelles du volume sont effacées.
set -euo pipefail

[[ $# -ge 2 ]] || { echo "Usage: CONFIRM=oui $0 <archive> <espace de noms> [release]" >&2; exit 2; }
archive=$1
namespace=$2
release=${3:-microcrm}
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib_volume.sh
. "$here/lib_volume.sh"

[[ "${CONFIRM:-}" = oui ]] || { echo "Les données actuelles seront effacées: relancer avec CONFIRM=oui." >&2; exit 1; }

if [[ "$archive" == *.dump ]]; then
  has_database || { echo "Aucune base PostgreSQL pour « $release » ($namespace)." >&2; exit 1; }
  # Lue AVANT d'effacer quoi que ce soit.
  db_exec pg_restore --list <"$archive" >/dev/null || { echo "Sauvegarde illisible: $archive" >&2; exit 1; }
  stop_back
  db_exec pg_restore -U microcrm -d microcrm --clean --if-exists --no-owner --exit-on-error <"$archive"
  echo "Données restaurées depuis $archive"
  exit 0
fi

tar -tzf "$archive" >/dev/null || { echo "Archive illisible: $archive" >&2; exit 1; }
has_data_volume || { echo "Aucun volume de données pour « $release » ($namespace)." >&2; exit 1; }

with_volume_pod # définit volume_pod (lib_volume.sh)
kubectl -n "$namespace" exec "$volume_pod" -- sh -c 'find /data -mindepth 1 -delete'
kubectl -n "$namespace" exec -i "$volume_pod" -- tar -C /data -xzf - <"$archive"
echo "Données restaurées depuis $archive"
