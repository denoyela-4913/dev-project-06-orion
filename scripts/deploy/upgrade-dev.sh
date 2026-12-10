#!/usr/bin/env bash
# But: raccourci pour « helm-deploy.sh upgrade dev » (minikube).
# Fonctionnement: remplace son processus par scripts/deploy/helm-deploy.sh, qui documente le déroulement.
# Usage: scripts/deploy/upgrade-dev.sh      (aucun argument ; variable SKIP_BUILD acceptée)
set -euo pipefail
exec "$(dirname "$0")/helm-deploy.sh" upgrade dev
