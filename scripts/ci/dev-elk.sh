#!/usr/bin/env bash
# But: job `dev-elk` du contrôle hebdomadaire (dev-scripts.yml) : démarrer l'application, par défaut en **staging**
# (mêmes fichiers Compose que la production, HTTPS), et la pile ELK, puis les
# éprouver réellement : relance d'une pile installée, trafic d'essai, 17 essais (scripts/elk/elk_check.py), collecte DORA
# et affichage des tableaux de bord dans un navigateur.
# Scénario : un échec arrête le job (les projets Compose sont supprimés dans tous les cas).
#   1. $app_env : démarrer l'application
#   2. Pile ELK : première installation
#   3. Pile ELK : relance d'une pile installée
#   4. Trafic : envoyer le trafic d'essai
#   5. ELK : essais de la pile
#   6. DORA : métriques
#   7. Kibana : tableaux de bord dans un navigateur
#   8. $app_env : arrêter et supprimer
# Usage: scripts/ci/dev-elk.sh     ou  scripts/ci_local.sh dev-elk
#   Docker, openssl, Python 3, curl et `gh` connecté requis ; historique Git complet avec les tags ; ports 4280,
#   4281, 4443, 5601, 8080 et 9200 libres ; environ 5 Gio de mémoire disponibles.
# Paramètres: ELK_APP_ENV (staging, défaut, ou dev), TRAFFIC_SECONDS (défaut 90).
# Produits: artifacts/elk/ (report.md, report.json, captures/) et artifacts/dora/. Les projets Compose ci-staging (ou
# ci-dev) et ci-elk sont supprimés à la fin, volumes compris. Le trafic est un trafic d'essai.
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=lib_ci.sh
. scripts/ci/lib_ci.sh

app_env=${ELK_APP_ENV:-staging}
case $app_env in
  staging) url=https://localhost:4443 ;;
  dev) url=http://localhost:4280 ;;
  *) echo "ELK_APP_ENV : staging ou dev" >&2; exit 2 ;;
esac
export ELK_PROJECT=ci-elk APP_PROJECT=ci-$app_env
elk_started=""
cleanup() {
  local status=$?
  log_close_step "$status"
  if [[ -n "$elk_started" ]]; then
    if [[ $status -ne 0 ]]; then
      diagnostic "état et journaux d'ELK"
      scripts/elk/elk.sh status || true
      scripts/elk/elk.sh logs --tail 60 || true
    fi
    scripts/elk/elk.sh destroy >/dev/null 2>&1 || true
  fi
  # compose_cleanup lit le code de sortie qui le précède : il est rétabli avant l'appel.
  if (exit "$status"); then compose_cleanup; else compose_cleanup; fi
}
trap cleanup EXIT
mkdir -p artifacts/elk artifacts/dora

title "$app_env : démarrer l'application"
running=$app_env
ci_compose up -d --build --wait --wait-timeout 300
end

title "Pile ELK : première installation"
elk_started=oui
scripts/elk/elk.sh start
end

# Une relance avec des données présentes a déjà fait échouer Kibana (mémoire insuffisante).
title "Pile ELK : relance d'une pile installée"
scripts/elk/elk.sh stop
scripts/elk/elk.sh start
end

title "Trafic : envoyer le trafic d'essai"
TRAFFIC_SECONDS=${TRAFFIC_SECONDS:-90} python3 scripts/elk/elk_traffic.py "$url"
end

title "ELK : essais de la pile"
status=0
python3 scripts/elk/elk_check.py "$url" >artifacts/elk/report.md || status=$?
cat artifacts/elk/report.md
[[ $status -eq 0 ]]
end

title "DORA : métriques"
scripts/elk/elk.sh dora --index >artifacts/dora/report.md
cat artifacts/dora/report.md
end

title "Kibana : tableaux de bord dans un navigateur"
scripts/elk/elk_captures.sh
end

title "$app_env : arrêter et supprimer"
compose_down
