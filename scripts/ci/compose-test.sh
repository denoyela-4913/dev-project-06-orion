#!/usr/bin/env bash
# But: job `compose-test` de la CI : déployer les images avec Docker Compose dans les trois environnements et vérifier
# santé, application, API à travers le front et écriture avec l'origine du navigateur (scripts/deploy/smoke_test.sh). Dans
# les trois, les journaux sont contrôlés : JSON, visites et erreurs présentes, aucune adresse (scripts/essais/check_logs.sh).
# Scénario : un échec arrête le job (l'environnement en cours est supprimé, journaux affichés).
#   1. dev : smoke test, en-têtes, journaux et proxy de confiance
#   2. staging : smoke test et journaux (HTTPS)
#   3. production : smoke test et journaux (HTTPS)
# Usage: scripts/ci/compose-test.sh     ou  scripts/ci_local.sh images compose-test       (Docker requis ; les ports
# 80, 443, 4280, 4443 et 8080 doivent être libres)
# Paramètres: BACK_IMAGE, FRONT_IMAGE (défaut microcrm-<partie>:ci).
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=lib_ci.sh
. scripts/ci/lib_ci.sh

check_logs() { scripts/essais/check_logs.sh "$1" env "COMPOSE_PROJECT=ci-$running" scripts/compose.sh "$running"; }

title "dev : smoke test, en-têtes, journaux et proxy de confiance"
compose_up dev
scripts/deploy/smoke_test.sh http://localhost:4280
scripts/essais/check_entetes.sh http://localhost:4280
check_logs http://localhost:4280
# Même environnement, avec un proxy de confiance : l'hôte, vu du front sous une adresse privée, joue ce rôle.
TRUSTED_PROXIES=private_ranges ci_compose up -d --no-build --wait --wait-timeout 180 front
scripts/essais/check_proxy.sh http://localhost:4280 env "COMPOSE_PROJECT=ci-$running" scripts/compose.sh "$running"
compose_down
end

# Staging et production en HTTPS, avec le certificat interne.
title "staging : smoke test et journaux (HTTPS)"
compose_up staging
SMOKE_INSECURE=1 scripts/deploy/smoke_test.sh https://localhost:4443
SMOKE_INSECURE=1 check_logs https://localhost:4443
compose_down
end

title "production : smoke test et journaux (HTTPS)"
compose_up production
SMOKE_INSECURE=1 scripts/deploy/smoke_test.sh https://localhost
SMOKE_INSECURE=1 check_logs https://localhost
compose_down
end
