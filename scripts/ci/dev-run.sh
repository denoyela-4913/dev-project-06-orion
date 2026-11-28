#!/usr/bin/env bash
# But: job `dev-run` (workflow « Scripts développeur ») : exécuter réellement run_back.sh, run_front.sh et run_all.sh.
# Fonctionnement: ports par défaut et personnalisés, API appelée en direct ou relayée par le front, HTTPS, données
# conservées, refus (nom déjà pris, conteneur d'une autre origine) et --stop. Conteneurs, réseau, volume et images
# portent des noms réservés (« ci-run… », « :ci-dev »), supprimés à la fin sauf les images. Les ports 4280, 8080,
# 14280, 14443, 15000, 15001 et 18081 doivent être libres.
# Usage: scripts/ci/dev-run.sh     ou  scripts/ci_local.sh dev-run       (Docker et curl requis)
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=lib_dev.sh
. scripts/lib_dev.sh

back_image=microcrm-back:ci-dev
front_image=microcrm-front:ci-dev
volume=ci-run-data
containers=(ci-run-front ci-run-back ci-run-other)

cleanup() {
  local status=$? name
  for name in "${containers[@]}"; do
    if docker container inspect "$name" >/dev/null 2>&1; then
      if [[ $status -ne 0 ]]; then
        echo "--- Journaux de $name après l'échec"
        docker logs --tail 50 "$name" || true
      fi
      docker rm --force "$name" >/dev/null || true
    fi
  done
  docker network rm ci-run-run >/dev/null 2>&1 || true
  docker volume rm "$volume" >/dev/null 2>&1 || true
}
trap cleanup EXIT
# Restes d'un essai interrompu : ces noms n'appartiennent qu'à ce script.
cleanup

absent() { ! docker container inspect "$1" >/dev/null 2>&1; }
get() { curl --silent --show-error --fail --insecure --max-time 10 "$@"; }
published() { docker port "$1" "$2/tcp"; }

echo "--- run_back.sh : port, données, options de docker run"
api=http://localhost:18081
# Origine du front lancé seul : autorisée par --cors, puis envoyée en en-tête comme le ferait un navigateur.
origin=http://localhost:14280
scripts/run_back.sh --name ci-run-back --image "$back_image" --build --port 18081 --data "$volume" \
  --cors "$origin" -- --memory 1g
get --output /dev/null "$api/actuator/health/readiness"
[[ $(published ci-run-back 8080) == 127.0.0.1:18081 ]] || fail "le back doit écouter sur 127.0.0.1:18081 seulement"
[[ $(docker container inspect --format '{{.HostConfig.Memory}}' ci-run-back) == 1073741824 ]] ||
  fail "l'option --memory après -- n'a pas été transmise à docker run"
pass "port demandé, boucle locale seule, options de docker run transmises"
email=temoin-run@example.net
id=$(add_person "$api" "$email" "$origin")
refuses "existe déjà" scripts/run_back.sh --name ci-run-back --image "$back_image" --port 18081

echo "--- run_front.sh : API appelée en direct par le navigateur"
scripts/run_front.sh --name ci-run-front --image "$front_image" --build --port 14280 --api-url "$api"
get --output /dev/null http://localhost:14280/healthz
config=$(get http://localhost:14280/config.js)
grep -qF "\"apiBaseUrl\": \"$api\"" <<<"$config" || fail "--api-url absent des réglages du front : $config"
pass "le front est réglé sur l'API demandée"
code=$(curl --silent --max-time 10 --output /dev/null --write-out '%{http_code}' \
  -H 'Origin: https://origine-etrangere.invalid' -H 'Content-Type: application/json' -d '{"firstName":"Intrus"}' \
  "$api/persons")
[[ $code == 403 ]] || fail "une origine absente de --cors doit être refusée (code $code)"
pass "seule l'origine de --cors peut écrire"
scripts/run_front.sh --name ci-run-front --stop
absent ci-run-front || fail "run_front.sh --stop n'a pas supprimé le conteneur"

echo "--- run_front.sh : HTTPS"
scripts/run_front.sh --name ci-run-front --image "$front_image" --https --port 14443
get --output /dev/null https://localhost:14443/healthz
pass "le front répond en HTTPS"
scripts/run_front.sh --name ci-run-front --stop

echo "--- --stop : conservation du volume, conteneur d'une autre origine"
scripts/run_back.sh --name ci-run-back --stop
absent ci-run-back || fail "run_back.sh --stop n'a pas supprimé le conteneur"
docker volume inspect "$volume" >/dev/null || fail "run_back.sh --stop a supprimé le volume"
docker create --name ci-run-other "$front_image" >/dev/null
refuses "n'a pas été lancé par ces scripts" scripts/run_back.sh --name ci-run-other --stop
if absent ci-run-other; then fail "un conteneur d'une autre origine a été supprimé"; fi
docker rm ci-run-other >/dev/null

echo "--- run_all.sh : ports personnalisés, API relayée, données déjà présentes"
run_all() {
  scripts/run_all.sh --name ci-run --front-image "$front_image" --back-image "$back_image" "$@"
}
run_all --front-port 15000 --back-port 15001 --data "$volume"
scripts/smoke_test.sh http://localhost:15000
get --output /dev/null http://localhost:15001/actuator/health/readiness
has_person http://localhost:15000/api "$id" "$email"
run_all --stop
for name in ci-run-front ci-run-back; do absent "$name" || fail "run_all.sh --stop a laissé $name"; done
if docker network inspect ci-run-run >/dev/null 2>&1; then fail "run_all.sh --stop a laissé le réseau"; fi
pass "run_all.sh --stop supprime les conteneurs et le réseau"

echo "--- run_all.sh : ports par défaut, HTTPS"
run_all
scripts/smoke_test.sh http://localhost:4280
get --output /dev/null http://localhost:8080/actuator/health/readiness
run_all --stop
run_all --https
SMOKE_INSECURE=1 scripts/smoke_test.sh https://localhost:4280
run_all --stop

echo "--- run_all.sh : un front qui ne démarre pas arrête aussi le back"
# L'image du back, lancée à la place du front, ne répond pas sur le port attendu.
refuses "le front n'a pas démarré" env RUN_TIMEOUT=60 scripts/run_all.sh --name ci-run \
  --front-image "$back_image" --back-image "$back_image"
for name in ci-run-front ci-run-back; do absent "$name" || fail "après l'échec, $name existe encore"; done
pass "l'échec du front arrête aussi le back"
