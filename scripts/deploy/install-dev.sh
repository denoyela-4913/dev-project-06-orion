#!/usr/bin/env bash
# But: raccourci pour « helm-deploy.sh install dev » (minikube).
# Fonctionnement: remplace son processus par scripts/deploy/helm-deploy.sh, qui documente le déroulement.
# Usage: scripts/deploy/install-dev.sh      (aucun argument ; variable SKIP_BUILD acceptée)
set -euo pipefail
exec "$(dirname "$0")/helm-deploy.sh" install dev
