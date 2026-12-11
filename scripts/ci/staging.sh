#!/usr/bin/env bash
# But: job `staging` de la CI : déployer dev puis staging avec Terraform et le chart Helm, faire un smoke test de
# chacun, puis sur staging les essais de backup + restore, rollback, réplicas et réseau.
# Scénario : les étapes, aux noms des groupes du journal, et le script de chacune.
#   1. Préparer : cluster, espaces de noms, images             (ce script)
#   2. dev : déployer et smoke test                            (deploy/deploy_demo.sh, deploy/verify_deployment.sh)
#   3. dev : supprimer                                         (deploy/deploy_demo.sh)
#   4. staging : déployer et smoke test                        (deploy/deploy_demo.sh, deploy/verify_deployment.sh)
#   5. staging : backup + restore, rollback                    (essais/essai_reprise.sh)
#   6. staging : réplicas (perte d'un pod, rolling update)     (essais/essai_replicas.sh)
#   7. staging : réseau (base inaccessible depuis le front)    (essais/essai_reseau.sh)
#   8. staging : supprimer                                     (deploy/deploy_demo.sh)
# Un échec arrête le scénario ; après l'étape 1, le diagnostic (état du cluster) est alors affiché.
# Images :
#   - PLANNED=true (une version est prévue) : le cluster tire les images candidates sur GHCR par leur empreinte ;
#   - sinon : les images locales microcrm-<partie>:ci sont chargées dans le cluster.
# Le cluster est celui de deploy/local/kind.yaml, créé avant par scripts/local/cluster.sh up.
# Dans GitHub Actions, la version déployée est écrite dans GITHUB_OUTPUT avant le déploiement : la notification la
# connaît même après un échec.
# Usage: scripts/local/cluster.sh up && scripts/ci_local.sh images staging   (Docker, Helm, Terraform, kubectl, Python 3)
# Paramètres: LOCAL_CLUSTER (kind par défaut, ou minikube) ; PLANNED, PLANNED_VERSION, BACK_DIGEST,
# FRONT_DIGEST (fournis par le job `candidate`).
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=../lib/lib_log.sh
. scripts/lib/lib_log.sh
# shellcheck source=../lib/lib_cluster.sh
. scripts/lib/lib_cluster.sh

title "Préparer : cluster, espaces de noms, images"
cluster_select || exit 2
cluster_require
# Terraform crée puis détruit ces espaces de noms : une installation existante ne doit pas être touchée.
for namespace in microcrm-dev microcrm-staging; do
  if kubectl get namespace "$namespace" >/dev/null 2>&1; then
    echo "L'espace de noms $namespace existe déjà. S'il ne contient rien à garder :" >&2
    echo "  kubectl delete namespace $namespace   (efface aussi ses données)" >&2
    exit 1
  fi
done

prefix=""
if [[ "${PLANNED:-}" == true ]]; then
  # Rien à charger : le cluster tire les images candidates (publiques), comme le ferait un cluster de production.
  version=${PLANNED_VERSION:?PLANNED_VERSION est obligatoire avec PLANNED=true}
  repository=${GITHUB_REPOSITORY:?GITHUB_REPOSITORY est obligatoire avec PLANNED=true}
  prefix="ghcr.io/${repository,,}/"
else
  if [[ -n "${GITHUB_SHA:-}" ]]; then version="ci-${GITHUB_SHA::12}"; else version=$(local_image_tag ci); fi
  cluster_load ci "$version"
fi
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then echo "version=$version" >>"$GITHUB_OUTPUT"; fi
end

# Diagnostic après un échec des étapes suivantes, puis récapitulatif des étapes (celles de deploy_demo.sh comprises).
state_on_failure() {
  local status=$?
  log_close_step "$status"
  if [[ $status -ne 0 ]]; then
    diagnostic "état du cluster après l'échec"
    kubectl get all,pvc -A || true
    kubectl get events -A --sort-by=.lastTimestamp | tail -40 || true
  fi
  log_finish "$status"
}
trap state_on_failure EXIT

KUBE_CONTEXT=$cluster_context scripts/deploy/deploy_demo.sh "$version" "$prefix"
