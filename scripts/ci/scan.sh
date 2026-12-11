#!/usr/bin/env bash
# But: job `scan` de la CI : Trivy sur le dépôt (dépendances, secrets, configurations) et sur les images construites.
# Bloquant sur une vulnérabilité critique ou haute qui a un correctif. Les images sont scannées même si le scan du
# dépôt a échoué : les deux résultats sont lus dans le même run. Un seul job : la base de vulnérabilités n'est
# téléchargée qu'une fois.
# Scénario : les deux étapes sont jouées même si la première échoue ; le job échoue alors. GitHub laisse les groupes
# repliés : l'annotation d'erreur du run nomme celui à déplier.
#   1. Trivy : dépôt (dépendances, secrets, configurations)
#   2. Trivy : images front et back
# Usage: scripts/ci/scan.sh     ou  scripts/ci_local.sh images scan       (Docker requis)
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=../lib/lib_log.sh
. scripts/lib/lib_log.sh

status=0
title "Trivy : dépôt (dépendances, secrets, configurations)"
if scripts/release/trivy.sh repo; then end; else end_ko; status=1; fi
title "Trivy : images front et back"
if scripts/release/trivy.sh image microcrm-front:ci microcrm-back:ci; then end; else end_ko; status=1; fi
exit "$status"
