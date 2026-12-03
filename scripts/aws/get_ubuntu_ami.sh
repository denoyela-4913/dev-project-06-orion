#!/usr/bin/env bash
# But: afficher l'image Ubuntu 24.04 LTS (amd64) la plus récente d'une région, pour la comparer à celle que Terraform
# lit dans le paramètre SSM de Canonical (deploy/terraform/aws/instance.tf).
# Usage: scripts/aws/get_ubuntu_ami.sh       (aucun paramètre)
# Paramètres: AWS_REGION (défaut eu-north-1). Lecture seule.
set -euo pipefail

[[ $# -eq 0 ]] || { echo "Usage: $0" >&2; exit 2; }

# 099720109477 : compte public de Canonical, éditeur d'Ubuntu (ce n'est pas un compte personnel).
aws ec2 describe-images --region "${AWS_REGION:-eu-north-1}" --owners 099720109477 \
  --filters "Name=name,Values=ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*" \
  --query 'sort_by(Images,&CreationDate)[-1].[ImageId,Name]' --output text
