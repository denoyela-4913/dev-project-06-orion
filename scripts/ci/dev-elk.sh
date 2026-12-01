#!/usr/bin/env bash
# But: job `dev-elk` du contrôle hebdomadaire (dev-scripts.yml) : démarrer l'application et la pile ELK, puis les
# éprouver réellement : relance d'une pile installée, trafic d'essai, 17 essais (scripts/elk_check.py), collecte DORA
# et affichage des tableaux de bord dans un navigateur.
# Usage: scripts/ci/dev-elk.sh     ou  scripts/ci_local.sh dev-elk
#   Docker, openssl, Python 3, curl et `gh` connecté requis ; historique Git complet avec les tags ; ports 4280,
#   5601, 8080 et 9200 libres ; environ 5 Gio de mémoire disponibles.
# Produits: artifacts/elk/ (report.md, report.json, captures/) et artifacts/dora/. Les projets Compose ci-dev et
# ci-elk sont supprimés à la fin, volumes compris. Le trafic est un trafic d'essai.
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=lib_ci.sh
. scripts/lib_ci.sh

export ELK_PROJECT=ci-elk APP_PROJECT=ci-dev
elk_started=""
cleanup() {
  local status=$?
  if [[ -n "$elk_started" ]]; then
    if [[ $status -ne 0 ]]; then
      end
      echo "--- État et journaux d'ELK après l'échec"
      scripts/elk.sh status || true
      scripts/elk.sh logs --tail 60 || true
    fi
    scripts/elk.sh destroy >/dev/null 2>&1 || true
  fi
  # compose_cleanup lit le code de sortie qui le précède : il est rétabli avant l'appel.
  if (exit "$status"); then compose_cleanup; else compose_cleanup; fi
}
trap cleanup EXIT
mkdir -p artifacts/elk artifacts/dora

title "Application"
running=dev
ci_compose up -d --build --wait --wait-timeout 300
end

title "Pile ELK : première installation"
elk_started=oui
scripts/elk.sh start
end

# Une relance avec des données présentes a déjà fait échouer Kibana (mémoire insuffisante).
title "Pile ELK : relance d'une pile installée"
scripts/elk.sh stop
scripts/elk.sh start
end

title "Trafic d'essai"
TRAFFIC_SECONDS=${TRAFFIC_SECONDS:-90} python3 scripts/elk_traffic.py
end

title "Essais de la pile"
status=0
python3 scripts/elk_check.py http://localhost:4280 >artifacts/elk/report.md || status=$?
cat artifacts/elk/report.md
[[ $status -eq 0 ]]
end

title "Métriques DORA"
scripts/elk.sh dora --index >artifacts/dora/report.md
cat artifacts/dora/report.md
end

title "Tableaux de bord dans un navigateur"
scripts/elk_captures.sh
end

compose_down
