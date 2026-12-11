# shellcheck shell=bash
# Fonctions communes à ci/compose-test.sh et ci/e2e.sh (à inclure avec `.`, pas à exécuter).
# Les essais utilisent des projets Compose « ci-<environnement> » : les conteneurs et les volumes d'une application
# lancée à la main (projets « microcrm-<environnement> ») ne sont pas touchés. Les ports doivent être libres.

export BACK_IMAGE=${BACK_IMAGE:-microcrm-back:ci}
export FRONT_IMAGE=${FRONT_IMAGE:-microcrm-front:ci}

# shellcheck source=../lib/lib_log.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/lib_log.sh"

# Environnement en cours d'essai. À la sortie : journaux si l'essai a échoué, puis suppression, volumes compris.
running=""
ci_compose() { COMPOSE_PROJECT="ci-$running" scripts/compose.sh "$running" "$@"; }
compose_cleanup() {
  local status=$?
  # L'étape en échec est refermée avant les journaux : ils ne restent pas repliés avec elle.
  log_close_step "$status"
  if [[ -n "$running" ]]; then
    if [[ $status -ne 0 ]]; then
      diagnostic "journaux de « $running »"
      ci_compose logs --tail 100 || true
    fi
    ci_compose down -v >/dev/null 2>&1 || true
  fi
  log_finish "$status"
}
trap compose_cleanup EXIT

compose_up() {
  running=$1
  ci_compose up -d --no-build --wait --wait-timeout 180
}
compose_down() {
  ci_compose down -v
  running=""
}
