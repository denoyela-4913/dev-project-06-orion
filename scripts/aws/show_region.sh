#!/usr/bin/env bash
# But: montrer d'où viendra la région AWS : profil, puis variables d'environnement qui passent avant lui.
# Usage: scripts/aws/show_region.sh       (aucun paramètre)
set -euo pipefail

[[ $# -eq 0 ]] || { echo "Usage: $0" >&2; exit 2; }

echo "profil             = |$(aws configure get region || true)|"
echo "AWS_REGION         = |${AWS_REGION:-}|"
echo "AWS_DEFAULT_REGION = |${AWS_DEFAULT_REGION:-}|"
