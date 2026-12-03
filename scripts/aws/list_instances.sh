#!/usr/bin/env bash
# But: lister les instances EC2 d'une région (identifiant, état, type, nom DNS, adresse publique, nom).
# Usage: scripts/aws/list_instances.sh [running|stopped|all]      (défaut : running)
# Paramètres: AWS_REGION (défaut eu-north-1). Lecture seule.
set -euo pipefail

state=${1:-running}
if [[ $# -gt 1 ]] || [[ ! "$state" =~ ^(running|stopped|all)$ ]]; then
  echo "Usage: $0 [running|stopped|all]" >&2
  exit 2
fi

filter=()
if [[ "$state" != all ]]; then filter=(--filters "Name=instance-state-name,Values=$state"); fi

echo "Instances : $state"
aws ec2 describe-instances --region "${AWS_REGION:-eu-north-1}" "${filter[@]}" \
  --query "Reservations[].Instances[].[InstanceId,State.Name,InstanceType,PublicDnsName,PublicIpAddress,Tags[?Key=='Name']|[0].Value]" \
  --output table
