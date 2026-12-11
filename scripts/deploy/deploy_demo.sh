#!/usr/bin/env bash
# But: déploiement de démonstration d'environnements avec Terraform sur le cluster de test (kind, ou minikube), puis
# backup + restore, rollback, réplicas et réseau sur staging.
# Fonctionnement: pour chaque environnement demandé (dev puis staging par défaut): `terraform apply`,
# contrôle des images déployées si leurs empreintes sont données, smoke test, et sur staging
# scripts/essais/essai_reprise.sh, essai_replicas.sh et essai_reseau.sh. Chaque environnement est détruit après sa
# vérification pour libérer le cluster. Chaque étape est un groupe de journal (scénario : scripts/ci/staging.sh).
# Usage: scripts/deploy/deploy_demo.sh <version des images> [préfixe de registre]
# Les images doivent être déjà présentes dans le cluster (ou lisibles dans le registre).
# Paramètres: KUBECONFIG, KUBE_CONTEXT (obligatoire: évite de viser par erreur un autre cluster),
# IMAGE_PULL_SECRET, RECOVERY=0 pour sauter les essais de staging, ENVIRONMENTS (liste, défaut « dev staging »),
# BACK_DIGEST et FRONT_DIGEST (empreintes `sha256:…`, ensemble: les pods désignent alors les images par elles).
set -euo pipefail

[[ $# -ge 1 ]] || { echo "Usage: KUBE_CONTEXT=<contexte> $0 <version> [préfixe]" >&2; exit 2; }
version=$1
prefix=${2:-}
context=${KUBE_CONTEXT:?KUBE_CONTEXT est obligatoire (contexte du cluster de test)}
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/lib_log.sh
. "$here/../lib/lib_log.sh"
# shellcheck source=../lib/lib_tf_local.sh
. "$here/../lib/lib_tf_local.sh"
read -r -a environments <<<"${ENVIRONMENTS:-dev staging}"
back_digest=${BACK_DIGEST:-}
front_digest=${FRONT_DIGEST:-}
for environment in "${environments[@]}"; do
  [[ "$environment" =~ ^(dev|staging)$ ]] || { echo "Environnement inconnu: $environment" >&2; exit 2; }
done
if [[ -n "$back_digest$front_digest" ]]; then
  for digest in "$back_digest" "$front_digest"; do
    [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] ||
      { echo "BACK_DIGEST et FRONT_DIGEST doivent être donnés ensemble, au format sha256:…" >&2; exit 2; }
  done
fi
state=$(mktemp -d)
cleanup() {
  local status=$?
  log_finish "$status"
  rm -rf "$state"
}
trap cleanup EXIT

[[ "$(kubectl config current-context)" = "$context" ]] ||
  { echo "Le contexte courant de kubectl doit être « $context »." >&2; exit 1; }

for environment in "${environments[@]}"; do
  echo
  echo "===== Environnement $environment: version $version ====="
  variables=(-var "image_tag=$version" -var "image_repository_prefix=$prefix")
  if [[ -n "$back_digest" ]]; then
    variables+=(-var "image_digests={back=\"$back_digest\",front=\"$front_digest\"}")
  fi
  if [[ -n "${IMAGE_PULL_SECRET:-}" ]]; then variables+=(-var "image_pull_secrets=[\"$IMAGE_PULL_SECRET\"]"); fi

  title "$environment : déployer et smoke test"
  tf_local apply "$environment" "$state/$environment.tfstate" "$context" "${variables[@]}"
  # Preuve que l'environnement exécute les images attendues, et pas seulement la bonne étiquette.
  if [[ -n "$back_digest" ]]; then
    for component in back front; do
      expected=$back_digest
      if [[ "$component" = front ]]; then expected=$front_digest; fi
      deployed=$(kubectl -n "microcrm-$environment" get deployment "microcrm-$component" \
        -o jsonpath='{.spec.template.spec.containers[0].image}')
      [[ "$deployed" = *"@$expected" ]] ||
        { echo "ÉCHEC: $component déploie $deployed au lieu de l'empreinte $expected" >&2; exit 1; }
      echo "$environment/$component: $deployed"
    done
  fi
  "$here/verify_deployment.sh" "microcrm-$environment"
  end

  if [[ "$environment" = staging ]] && [[ "${RECOVERY:-1}" = 1 ]]; then
    # Comme l'installation par Terraform: pas d'ingress sur le cluster de démonstration.
    options=(--set "images.repositoryPrefix=$prefix" --set ingress.enabled=false)
    if [[ -n "$back_digest" ]]; then
      options+=(--set "images.digests.back=$back_digest" --set "images.digests.front=$front_digest")
    fi
    if [[ -n "${IMAGE_PULL_SECRET:-}" ]]; then options+=(--set "imagePullSecrets[0].name=$IMAGE_PULL_SECRET"); fi
    title "$environment : backup + restore, rollback"
    "$here/../essais/essai_reprise.sh" staging "$version" "${options[@]}"
    end
    # Plusieurs instances du back, sur la base commune (values-prodlike.yaml): perte d'un pod, mise à jour sans coupure.
    title "$environment : réplicas (perte d'un pod, rolling update)"
    "$here/../essais/essai_replicas.sh" "microcrm-$environment"
    end
    title "$environment : réseau (base inaccessible depuis le front)"
    "$here/../essais/essai_reseau.sh" "microcrm-$environment"
    end
  fi

  title "$environment : supprimer"
  tf_local destroy "$environment" "$state/$environment.tfstate" "$context" "${variables[@]}" >/dev/null
  end
  echo "Environnement $environment vérifié puis supprimé."
done
