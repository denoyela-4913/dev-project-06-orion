#!/usr/bin/env bash
# But: lister les types d'instances éligibles à l'offre gratuite dans une région.
# Usage: scripts/aws/list_free_tier_types.sh       (aucun paramètre)
# Paramètres: AWS_REGION (défaut eu-north-1). Lecture seule.
set -euo pipefail

[[ $# -eq 0 ]] || { echo "Usage: $0" >&2; exit 2; }

aws ec2 describe-instance-types --region "${AWS_REGION:-eu-north-1}" \
  --filters Name=free-tier-eligible,Values=true --query 'InstanceTypes[].InstanceType' --output text
