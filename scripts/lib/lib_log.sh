# shellcheck shell=bash
# Journal d'un job : étapes nommées, leur résultat, un récapitulatif. À inclure avec `.`, pas à exécuter.
#
# GitHub n'affiche ✓/✗/en cours que par étape du workflow, et un job n'en a qu'une : le script. Il donne donc lui-même
# ce suivi. Une étape est un groupe repliable de GitHub (un simple titre sur un poste), suivi hors du groupe de sa
# ligne de résultat : « ✓ titre (12 s) » ou « ✗ titre (12 s) ». Dans le journal, la dernière étape sans ✓ est celle en
# cours. Un échec ajoute une annotation (page du run) qui nomme l'étape ; les groupes restent repliés dans GitHub.
#
# title <texte>           ouvre une étape (ferme la précédente, en réussite)
# end / end_ko            ferme l'étape ouverte en réussite / en échec, sans arrêter le script
# log_close_step <code>   ferme l'étape ouverte selon un code de sortie
# log_finish <code>       log_close_step, puis le récapitulatif (étapes des processus enfants comprises) et le
#                         tableau du résumé du job, par le processus qui a ouvert la première étape
# fail <message>          « ÉCHEC: … » sur la sortie d'erreur, puis exit 1 ; pass <message> : « OK: … »
# diagnostic <texte>      « !!! Diagnostic : … », à afficher après un échec, hors étape
#
# Sans `trap EXIT` à lui, un script qui ouvre une étape reçoit celui de la bibliothèque. Un script qui a le sien
# commence par `local status=$?` puis `log_close_step "$status"` (ou `log_finish "$status"` en dernier).
# Les étapes sont notées dans un fichier dont le chemin passe par l'environnement : un script lancé par un autre
# ajoute les siennes au récapitulatif du premier.

log_step=""
log_step_start=0

log_duration() {
  local seconds=$1
  if ((seconds < 60)); then
    echo "$seconds s"
  elif ((seconds % 60 == 0)); then
    echo "$((seconds / 60)) min"
  else
    echo "$((seconds / 60)) min $((seconds % 60)) s"
  fi
}

# Dans la propriété d'une commande GitHub, « % », « : » et « , » sont écrits en %xx.
log_escape() {
  local text=$1
  text=${text//%/%25}
  text=${text//:/%3A}
  text=${text//,/%2C}
  echo "$text"
}

log_install_trap() {
  if [[ -z "$(trap -p EXIT)" ]]; then
    trap 'log_finish $?' EXIT
  fi
}

title() {
  log_close_step 0
  if [[ -z "${LOG_RECAP_FILE:-}" ]]; then
    LOG_RECAP_FILE=$(mktemp)
    LOG_RECAP_OWNER=$$
    export LOG_RECAP_FILE LOG_RECAP_OWNER
  fi
  log_install_trap
  log_step=$*
  log_step_start=$SECONDS
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then echo "::group::$*"; else echo "--- $*"; fi
}

log_close_step() {
  local code=${1:-0} elapsed duration
  [[ -n "$log_step" ]] || return 0
  elapsed=$((SECONDS - log_step_start))
  duration=$(log_duration "$elapsed")
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then echo "::endgroup::"; fi
  if ((code == 0)); then
    echo "✓ $log_step ($duration)"
    printf 'ok\t%s\t%s\n' "$elapsed" "$log_step" >>"$LOG_RECAP_FILE"
  else
    echo "✗ $log_step ($duration)"
    if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
      echo "::error title=$(log_escape "$log_step")::Étape en échec après $duration"
    fi
    printf 'ko\t%s\t%s\n' "$elapsed" "$log_step" >>"$LOG_RECAP_FILE"
  fi
  log_step=""
}

end() { log_close_step 0; }
end_ko() { log_close_step 1; }

log_recap() {
  local status seconds name total=0 count=0 mark cell job=${GITHUB_JOB:-$(basename "$0" .sh)}
  count=$(wc -l <"$LOG_RECAP_FILE")
  ((count >= 2)) || return 0
  echo
  echo "===== Récapitulatif : $job ====="
  while IFS=$'\t' read -r status seconds name; do
    mark="✓"
    if [[ $status == ko ]]; then mark="✗"; fi
    echo "$mark $name ($(log_duration "$seconds"))"
    total=$((total + seconds))
  done <"$LOG_RECAP_FILE"
  echo "Total : $(log_duration "$total")"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
      echo "### $job"
      echo
      echo "| | Étape | Durée |"
      echo "|---|---|---|"
      while IFS=$'\t' read -r status seconds name; do
        mark="✅"
        if [[ $status == ko ]]; then mark="❌"; fi
        cell=${name//|/\\|}
        echo "| $mark | $cell | $(log_duration "$seconds") |"
      done <"$LOG_RECAP_FILE"
      echo
      echo "Total : $(log_duration "$total")"
      echo
    } >>"$GITHUB_STEP_SUMMARY"
  fi
}

log_finish() {
  log_close_step "${1:-0}"
  if [[ -n "${LOG_RECAP_FILE:-}" && "${LOG_RECAP_OWNER:-}" == "$$" ]]; then
    log_recap
    rm -f "$LOG_RECAP_FILE"
    LOG_RECAP_OWNER=""
  fi
  return 0
}

fail() { echo "ÉCHEC: $*" >&2; exit 1; }
pass() { echo "OK: $*"; }
diagnostic() { echo "!!! Diagnostic : $*"; }
