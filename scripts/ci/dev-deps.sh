#!/usr/bin/env bash
# But: job `dev-deps` (workflow « Scripts développeur ») : exécuter réellement scripts/dev/deps.sh.
# Fonctionnement: `install`, `outdated` puis `lock` sur le front et le back. `lock` ne doit rien modifier : un écart
# signale un verrou en retard sur le projet. Les fichiers qu'il aurait réécrits sont laissés en place, à relire.
# Scénario : un écart des verrous arrête le job. Une étape par action :
#   1. deps.sh : $action   (install, puis outdated, puis lock)
# Usage: scripts/ci/dev-deps.sh     ou  scripts/ci_local.sh dev-deps       (Node, JDK 21 et Git requis)
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=lib_dev.sh
. scripts/ci/lib_dev.sh

# Fichiers que `install` et `lock` ne doivent pas changer.
locks=(front/package.json front/package-lock.json back/gradle.lockfile)
unchanged() { [[ -z $(git status --porcelain -- "${locks[@]}") ]]; }
# Vérifié avant de commencer : une modification en cours serait prise pour un écart, ou mêlée à une réécriture.
unchanged || fail "des modifications sont en cours dans : ${locks[*]} (les commiter ou les mettre de côté)"

for action in install outdated lock; do
  title "deps.sh : $action"
  scripts/dev/deps.sh "$action"
  if ! unchanged; then
    git diff --stat -- "${locks[@]}"
    git diff -- "${locks[@]}" | head -80
    fail "deps.sh $action a modifié les verrous"
  fi
  pass "deps.sh $action, verrous inchangés"
done
