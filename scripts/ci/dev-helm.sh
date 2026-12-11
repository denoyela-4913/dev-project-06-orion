#!/usr/bin/env bash
# But: job `dev-helm` (workflow « Scripts développeur ») : exécuter réellement helm-deploy.sh et ses raccourcis
# install-*.sh et upgrade-*.sh, sur minikube.
# Fonctionnement: en dev puis en staging, installation, refus d'une seconde installation, `status`, `open`, mise à
# niveau vers de nouvelles images (même code, autre label de révision), `uninstall`. En staging, une donnée créée
# doit survivre à la mise à niveau, qui doit d'abord l'avoir sauvegardée, puis au retour arrière lancé à la main
# (rollback.sh), et le volume reste après `uninstall`.
# Le script refuse de commencer si microcrm-dev ou microcrm-staging existe : il ne supprime que ce qu'il a créé.
# Comme helm-deploy.sh, il reconstruit les images « microcrm-<partie>:local ».
# Usage: minikube start && scripts/ci_local.sh dev-helm       (Docker, Helm, kubectl, minikube, Python 3, curl)
# Paramètres: LOCAL_PORT (port de `open` pendant l'essai, défaut 18082).
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=../lib/lib_minikube.sh
. scripts/lib/lib_minikube.sh
# shellcheck source=lib_dev.sh
. scripts/ci/lib_dev.sh

require_minikube
for namespace in microcrm-dev microcrm-staging; do
  if kubectl get namespace "$namespace" >/dev/null 2>&1; then
    echo "L'espace de noms $namespace existe déjà : cet essai le supprimerait. S'il ne contient rien à garder :" >&2
    echo "  kubectl delete namespace $namespace   (efface aussi ses données)" >&2
    exit 1
  fi
done

backups=$(mktemp -d)
forward=""
cleanup() {
  local status=$?
  if [[ -n $forward ]]; then kill "$forward" 2>/dev/null || true; fi
  if [[ $status -ne 0 ]]; then
    echo "--- État du cluster après l'échec"
    kubectl get all,pvc -A || true
    kubectl get events -A --sort-by=.lastTimestamp | tail -40 || true
  fi
  # Les deux espaces de noms étaient absents au départ : tout ce qu'ils contiennent vient de cet essai.
  kubectl delete namespace microcrm-dev microcrm-staging --ignore-not-found --wait=true >/dev/null || true
  rm -rf "$backups"
}
trap cleanup EXIT
export BACKUP_DIR=$backups
port=${LOCAL_PORT:-18082}
base=http://localhost:$port

# `open` ne rend pas la main : lancé en arrière-plan, puis arrêté. Il remplace son processus par kubectl.
open_app() {
  LOCAL_PORT=$port scripts/deploy/helm-deploy.sh open "$1" >/dev/null &
  forward=$!
}
close_app() {
  kill "$forward"
  wait "$forward" 2>/dev/null || true
  forward=""
}
image_of() { kubectl -n "$1" get deployment microcrm-back -o jsonpath='{.spec.template.spec.containers[0].image}'; }
revision_of() {
  helm status microcrm -n "$1" -o json | python3 -c 'import json, sys; print(json.load(sys.stdin)["version"])'
}

for env_name in dev staging; do
  namespace=microcrm-$env_name
  echo "--- $env_name : installation"
  refuses "Rien à mettre à jour" env SKIP_BUILD=1 "scripts/deploy/upgrade-$env_name.sh"
  "scripts/deploy/install-$env_name.sh"
  first=$(image_of "$namespace")
  refuses "Déjà installé" env SKIP_BUILD=1 "scripts/deploy/install-$env_name.sh"
  state=$(scripts/deploy/helm-deploy.sh status "$env_name")
  grep -q 'STATUS: deployed' <<<"$state" || fail "status ne montre pas une release déployée : $state"
  grep -q 'pod/microcrm-back' <<<"$state" || fail "status ne montre pas le pod du back"
  pass "status montre la release et ses pods"
  open_app "$env_name"
  scripts/deploy/smoke_test.sh "$base"
  if [[ $env_name == staging ]]; then
    email=temoin-helm@example.net
    id=$(add_person "$base/api" "$email" "$base")
  fi
  close_app

  echo "--- $env_name : mise à niveau"
  # Un autre label change l'identité des images, donc leur étiquette, sans toucher au code.
  IMAGE_REVISION="essai-mise-a-niveau-$$" "scripts/deploy/upgrade-$env_name.sh"
  second=$(image_of "$namespace")
  [[ $second != "$first" ]] || fail "la mise à niveau n'a pas remplacé l'image ($first)"
  [[ $(revision_of "$namespace") == 2 ]] || fail "révision Helm attendue : 2"
  pass "nouvelle image déployée : $second"
  open_app "$env_name"
  scripts/deploy/smoke_test.sh "$base"
  if [[ $env_name == staging ]]; then
    has_person "$base/api" "$id" "$email"
    archive=$(find "$backups" -name "$namespace-*.tar.gz" -size +0 | head -n 1)
    [[ -n $archive ]] || fail "aucune sauvegarde avant la mise à niveau"
    pass "les données ont été sauvegardées avant la mise à niveau"
  fi
  close_app

  if [[ $env_name == staging ]]; then
    # Sans révision, comme un opérateur : deploy.sh, seul autre appelant, en donne toujours une (job `staging`).
    echo "--- $env_name : retour arrière à la main"
    scripts/deploy/rollback.sh "$namespace"
    [[ $(image_of "$namespace") == "$first" ]] || fail "le retour arrière n'a pas rétabli l'image $first"
    open_app "$env_name"
    scripts/deploy/smoke_test.sh "$base"
    has_person "$base/api" "$id" "$email"
    close_app
    pass "rollback.sh sans révision rétablit la version précédente, données comprises"
  fi

  echo "--- $env_name : désinstallation"
  scripts/deploy/helm-deploy.sh uninstall "$env_name"
  if helm status microcrm -n "$namespace" >/dev/null 2>&1; then fail "la release existe encore"; fi
  if [[ $env_name == staging ]]; then
    kubectl -n "$namespace" get persistentvolumeclaim microcrm-data >/dev/null ||
      fail "uninstall a supprimé le volume de données"
    pass "le volume de données est conservé"
  fi
  # La place est libérée avant l'environnement suivant (le cluster d'un poste ou d'un runner est petit).
  kubectl delete namespace "$namespace" --wait=true >/dev/null
done
