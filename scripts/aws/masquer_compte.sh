#!/usr/bin/env bash
# But: retirer le numéro de compte AWS des journaux avant de les publier en artefact. Le dépôt est public, et le masquage
# des secrets par GitHub ne porte que sur le journal affiché, pas sur les fichiers.
# Fonctionnement: lit le numéro dans l'ARN du rôle et le remplace par <compte> dans tous les fichiers du dossier.
# Usage: AWS_ROLE_ARN=… scripts/aws/masquer_compte.sh <dossier>   (dossier absent : rien à faire)
set -euo pipefail

[[ $# -eq 1 ]] || { echo "Usage: $0 <dossier>" >&2; exit 2; }
account=$(cut -d: -f5 <<<"${AWS_ROLE_ARN:-}")
# Sans numéro lisible, on échoue : l'artefact ne doit pas partir tel quel.
[[ "$account" =~ ^[0-9]{12}$ ]] || { echo "AWS_ROLE_ARN : numéro de compte illisible" >&2; exit 1; }
[[ -d "$1" ]] || exit 0
find "$1" -type f -exec sed -i "s/$account/<compte>/g" {} +
