# shellcheck shell=bash
# Titres des journaux : groupes repliables dans GitHub, simple titre sur un poste. À inclure avec `.`, pas à exécuter.
# `title <texte>` ouvre une étape, `end` la ferme. GitHub n'imbrique pas les groupes : `title` ferme celui qui reste
# ouvert avant d'en ouvrir un autre.
# `end` sans étape ouverte ne fait rien : un `trap` peut l'appeler sans savoir où le script s'est arrêté.

log_group_open=""
title() {
  end
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then echo "::group::$*"; log_group_open=1; else echo "--- $*"; fi
}
end() {
  if [[ -n "$log_group_open" ]]; then echo "::endgroup::"; log_group_open=""; fi
}
