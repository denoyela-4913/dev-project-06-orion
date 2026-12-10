#!/usr/bin/env bash
# But: sauvegarder les données du back d'une release dans un fichier local.
# Fonctionnement, base PostgreSQL séparée (staging, production): `pg_dump` au format personnalisé, back en marche, aucune
# coupure; fichier `.dump`. Volume HSQLDB: sauvegarde à froid, car copier les fichiers d'une base en cours d'écriture ne garantit pas leur
# cohérence. Le back est arrêté (0 instance), un pod temporaire monte le volume et son contenu est copié, puis le
# back est relancé, même si la copie échoue. Coupure de service le temps de la copie et du redémarrage du back.
# Usage: scripts/deploy/backup.sh <espace de noms> [release]
# Paramètres: BACKUP_DIR (défaut ./backups). Sans volume (données en mémoire), le script le dit et réussit.
set -euo pipefail

[[ $# -ge 1 ]] || { echo "Usage: $0 <espace de noms> [release]" >&2; exit 2; }
namespace=$1
release=${2:-microcrm}
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib_volume.sh
. "$here/lib_volume.sh"

directory=${BACKUP_DIR:-backups}
# Les données comprennent des informations personnelles: sauvegarde lisible par son seul propriétaire.
umask 077

if has_database; then
  mkdir -p "$directory"
  dump="$directory/${namespace}-${release}-$(date -u +%Y%m%dT%H%M%SZ).dump"
  db_exec pg_dump -U microcrm -d microcrm --format=custom >"$dump.partial"
  # Une sauvegarde vide ou illisible ne doit pas passer pour réussie: pg_restore --list la lit sans rien restaurer.
  db_exec pg_restore --list <"$dump.partial" >/dev/null
  mv "$dump.partial" "$dump"
  echo "Sauvegarde écrite: $dump"
  exit 0
fi

if ! has_data_volume; then
  echo "Aucune base ni volume de données pour « $release » ($namespace): rien à sauvegarder."
  exit 0
fi

mkdir -p "$directory"
archive="$directory/${namespace}-${release}-$(date -u +%Y%m%dT%H%M%SZ).tar.gz"

with_volume_pod # définit volume_pod (lib_volume.sh)
kubectl -n "$namespace" exec "$volume_pod" -- tar -C /data -czf - . >"$archive.partial"
tar -tzf "$archive.partial" >/dev/null
mv "$archive.partial" "$archive"
echo "Sauvegarde écrite: $archive"
