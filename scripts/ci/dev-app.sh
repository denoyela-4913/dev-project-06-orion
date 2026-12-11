#!/usr/bin/env bash
# But: job `dev-app` (workflow « Scripts développeur ») : exécuter réellement scripts/dev/app.sh, en dev et en staging.
# Fonctionnement: `start`, test de déploiement, `status`, `logs`, `stop`. En staging, une donnée créée doit survivre
# à un arrêt puis à un redémarrage. Les essais utilisent les projets Compose « ci-<environnement> » et les images
# « microcrm-<partie>:ci-dev » : une application lancée à la main n'est pas touchée. Les ports 4280, 8080, 4281 et
# 4443 doivent être libres. Les volumes de ces projets sont supprimés à la fin.
# Scénario : un échec arrête le job (les projets Compose sont supprimés dans tous les cas).
#   1. dev : start, smoke test, API, status, logs, stop
#   2. staging : start, smoke test, donnée conservée après stop et start
# Usage: scripts/ci/dev-app.sh     ou  scripts/ci_local.sh dev-app       (Docker et curl requis)
set -euo pipefail
cd "$(dirname "$0")/../.."
export BACK_IMAGE=microcrm-back:ci-dev FRONT_IMAGE=microcrm-front:ci-dev
# shellcheck source=lib_ci.sh
. scripts/ci/lib_ci.sh
# shellcheck source=lib_dev.sh
. scripts/ci/lib_dev.sh

app() { COMPOSE_PROJECT="ci-$running" scripts/dev/app.sh "$1" "$running"; }

containers() { docker ps --quiet --filter "label=com.docker.compose.project=ci-$running"; }

check_status_and_logs() {
  local status logs code=0
  status=$(app status)
  for service in back front; do
    grep -q "ci-$running-$service" <<<"$status" || fail "status ne montre pas le service $service : $status"
  done
  pass "status montre le back et le front"
  # `logs` suit les journaux sans fin : arrêté après 15 s (code 124 de `timeout`).
  logs=$(COMPOSE_PROJECT="ci-$running" timeout 15 scripts/dev/app.sh logs "$running" 2>&1) || code=$?
  [[ $code -eq 124 ]] || fail "logs s'est arrêté de lui-même (code $code) : $logs"
  grep -q '^back' <<<"$logs" || fail "logs ne montre pas le back"
  grep -q '^front' <<<"$logs" || fail "logs ne montre pas le front"
  pass "logs suit le back et le front"
}

check_stop() {
  app stop
  [[ -z $(containers) ]] || fail "des conteneurs tournent encore après stop"
  pass "stop arrête les conteneurs"
}

title "dev : start, smoke test, API, status, logs, stop"
running=dev
output=$(app start | tee /dev/stderr)
grep -qF 'http://localhost:4280' <<<"$output" || fail "start n'affiche pas l'adresse"
scripts/deploy/smoke_test.sh http://localhost:4280
curl --silent --show-error --fail --max-time 10 --output /dev/null http://localhost:8080/organizations ||
  fail "l'API n'est pas joignable sur le port 8080"
pass "l'API répond sur le port 8080"
check_status_and_logs
check_stop
# `down -v` du projet de CI, avant de changer d'environnement.
compose_down
end

title "staging : start, smoke test, donnée conservée après stop et start"
running=staging
base=https://localhost:4443
app start
SMOKE_INSECURE=1 scripts/deploy/smoke_test.sh "$base"
email=temoin-app@example.net
id=$(add_person "$base/api" "$email" "$base")
check_status_and_logs
check_stop
app start
SMOKE_INSECURE=1 scripts/deploy/smoke_test.sh "$base"
has_person "$base/api" "$id" "$email"
check_stop
compose_down
end
