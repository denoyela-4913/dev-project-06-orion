#!/usr/bin/env bash
# But: job `e2e` de la CI : un vrai navigateur parcourt l'application construite, lancée avec Compose (création,
# modification, suppression, liens, saisie refusée, API indisponible ; e2e/tests/).
# Fonctionnement: lance l'environnement dev puis scripts/dev/e2e.sh, l'outil Playwright.
# Scénario : un échec arrête le job (l'environnement est supprimé dans tous les cas).
#   1. dev : démarrer avec Compose
#   2. Playwright : parcours dans un navigateur
#   3. dev : arrêter et supprimer
# Usage: scripts/ci/e2e.sh     ou  scripts/ci_local.sh images e2e       (Docker requis)
# Paramètres: BACK_IMAGE, FRONT_IMAGE (défaut microcrm-<partie>:ci).
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=lib_ci.sh
. scripts/ci/lib_ci.sh

title "dev : démarrer avec Compose"
compose_up dev
title "Playwright : parcours dans un navigateur"
scripts/dev/e2e.sh http://localhost:4280
title "dev : arrêter et supprimer"
compose_down
