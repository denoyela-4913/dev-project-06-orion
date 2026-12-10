#!/usr/bin/env bash
# But: lancer Docker Compose avec les fichiers d'un environnement, sans les recopier à la main.
# Usage: scripts/compose.sh <dev|staging|production> <commande compose...>
# Exemples: scripts/compose.sh dev up -d --build --wait
#           scripts/compose.sh staging logs -f back
#           scripts/compose.sh dev down
# Paramètres: IMAGES (BACK_IMAGE, FRONT_IMAGE) pour lancer des images publiées au lieu de les construire.
# Staging et production lancent aussi PostgreSQL (service `db`) ; openssl est requis pour créer son mot de passe.
set -euo pipefail

usage() { echo "Usage: $0 <dev|staging|production> <commande compose...>" >&2; exit 2; }
[[ $# -ge 2 ]] || usage
env_name=$1
shift

dir="$(cd "$(dirname "$0")/../deploy/compose" && pwd)"
case $env_name in
  dev) files=(compose.yaml compose.dev.yaml) ;;
  # Mêmes fichiers pour les deux : seul le fichier env diffère.
  staging | production) files=(compose.yaml compose.hardened.yaml) ;;
  *) usage ;;
esac

# Staging et production : mot de passe de la base dans deploy/compose/secrets/db_password (secret Compose, ignoré par
# Git). Créé une seule fois : le régénérer alors que le volume `db-data` existe empêcherait le back de se connecter.
if [[ $env_name != dev && ! -f "$dir/secrets/db_password" ]]; then
  # Fichier en 644 : Compose le monte tel quel, avec les droits du poste, et les utilisateurs du conteneur (`postgres`
  # et celui du back) ne sont pas le propriétaire. La protection est celle du dossier, en 700.
  mkdir -p "$dir/secrets"
  chmod 700 "$dir/secrets"
  (umask 022 && openssl rand -hex 24 >"$dir/secrets/db_password")
  echo "Mot de passe de la base créé : deploy/compose/secrets/db_password" >&2
fi

args=()
for file in "${files[@]}"; do args+=(-f "$dir/$file"); done
# Un nom de projet par environnement : volumes et réseaux séparés.
# COMPOSE_ENV_FILE et COMPOSE_PROJECT: réservés à scripts/deploy/check_parity.sh, qui compare deux environnements à
# valeurs égales ; COMPOSE_PROJECT sert aussi à scripts/ci/lib_ci.sh, pour ne pas toucher aux volumes locaux.
exec docker compose -p "${COMPOSE_PROJECT:-microcrm-$env_name}" \
  --env-file "${COMPOSE_ENV_FILE:-$dir/env/$env_name.env}" "${args[@]}" "$@"
