#!/usr/bin/env bash
# But: job `infra-check` de la CI. Chart Helm, parité staging et production, scripts et Terraform, sans cluster : ce
# qui servira au déploiement doit se construire pour les trois environnements.
# Scénario : les étapes, aux noms des groupes du journal, dans l'ordre. Un échec arrête le job.
#    1. Chart Helm : lint et template des trois environnements
#    2. Parité : staging identique à la production, hors valeurs d'installation
#    3. Chart Helm : base séparée exigée en staging et en production seulement
#    4. Chart Helm : images désignées par leur empreinte
#    5. Chart Helm : refus de plusieurs instances sans base séparée, et de trop de connexions
#    6. Chart Helm : pause avant l'arrêt du front et du back quand il y a plusieurs instances
#    7. ShellCheck : scripts
#    8. ELK : fichier Compose valide
#    9. Ansible : syntaxe des playbooks et ansible-lint (environnement Python jetable)
#   10. Terraform : mise en forme
#   11. Terraform poste et CI : validation et tests (fournisseurs simulés)
#   12. Terraform AWS : validation et tests (fournisseur simulé, sans compte ni ressource)
#   13. Terraform AWS EKS : validation et tests (fournisseur simulé)
#   14. Terraform AWS-CI (rôle OIDC de la CI) : validation et tests (fournisseur simulé)
#   15. Terraform ELK : validation et tests (fournisseur simulé)
#   16. Terraform : tests du module $module (fournisseurs simulés, sans cluster)
#       (une étape par module : platform, database, application)
# Usage: scripts/ci/infra-check.sh     ou  scripts/ci_local.sh infra-check       (Docker, Helm et Terraform requis)
set -euo pipefail
cd "$(dirname "$0")/../.."

# shellcheck source=../lib/lib_log.sh
. scripts/lib/lib_log.sh
chart=deploy/helm/microcrm

title "Chart Helm : lint et template des trois environnements"
for environment in dev staging production; do
  values=()
  if [[ "$environment" != dev ]]; then values+=(--values "$chart/values-prodlike.yaml"); fi
  values+=(--values "$chart/values-$environment.yaml")
  helm lint "$chart" --strict "${values[@]}"
  helm template microcrm "$chart" "${values[@]}" >/dev/null
done
end

title "Parité : staging identique à la production, hors valeurs d'installation"
scripts/deploy/check_parity.sh
end

# Staging et production exigent PostgreSQL au démarrage du back, même si le profil Spring est faux ; les autres non.
title "Chart Helm : base séparée exigée en staging et en production seulement"
for environment in dev staging production; do
  values=()
  if [[ "$environment" != dev ]]; then values+=(--values "$chart/values-prodlike.yaml"); fi
  count=$(helm template microcrm "$chart" "${values[@]}" --values "$chart/values-$environment.yaml" |
    grep -c 'name: APP_REQUIRE_EXTERNAL_DATABASE' || true)
  if [[ "$environment" == dev ]]; then expected=0; else expected=1; fi
  [[ "$count" -eq "$expected" ]] || fail "APP_REQUIRE_EXTERNAL_DATABASE: $count en $environment, $expected attendu"
done
end

# Le déploiement par empreinte ne sert que sur `main` : il est contrôlé ici sur chaque branche.
title "Chart Helm : images désignées par leur empreinte"
digest="sha256:$(printf '0%.0s' {1..64})"
rendered=$(helm template microcrm "$chart" \
  --set "images.digests.back=$digest" --set "images.digests.front=$digest")
[[ $(grep -cE "image: \"microcrm-(back|front)@$digest\"" <<<"$rendered") -eq 2 ]] ||
  fail "les deux images ne sont pas désignées par leur empreinte"
if helm template microcrm "$chart" --set images.digests.back=latest >/dev/null 2>&1; then
  fail "le chart devrait refuser une empreinte invalide"
fi
end

title "Chart Helm : refus de plusieurs instances sans base séparée, et de trop de connexions"
if helm template microcrm "$chart" --set back.replicas=2 >/dev/null 2>&1; then
  fail "le chart devrait refuser back.replicas=2 sans base séparée (HSQLDB)"
fi
# Avec la base séparée: 2 instances sont permises; (2 + 1) x 40 = 120 dépasse max_connections (100).
helm template microcrm "$chart" --set database.enabled=true --set back.replicas=2 >/dev/null ||
  fail "le chart devrait accepter 2 instances avec une base séparée"
if helm template microcrm "$chart" --set database.enabled=true --set back.replicas=2 --set database.poolSize=40 \
  >/dev/null 2>&1; then
  fail "le chart devrait refuser des instances et un pool qui dépassent max_connections"
fi
if helm template microcrm "$chart" --set database.enabled=true --set back.persistence.enabled=true >/dev/null 2>&1; then
  fail "le chart devrait refuser la base séparée avec le volume HSQLDB"
fi
end

# Sans pause, un pod qui s'éteint reçoit encore des requêtes pendant une mise à jour (4 échecs le 13/12/2026, front seul).
title "Chart Helm : pause avant l'arrêt du front et du back quand il y a plusieurs instances"
for component in front back; do
  for replicas in 1 2; do
    count=$(helm template microcrm "$chart" --set database.enabled=true --set "$component.replicas=$replicas" \
      --show-only "templates/$component-deployment.yaml" | grep -c 'preStop:' || true)
    [[ "$count" -eq $((replicas - 1)) ]] || fail "$component avec $replicas instance(s) : $count preStop"
  done
done
end

# Ici et non dans `lint`, réservé à ESLint et hadolint.
title "ShellCheck : scripts"
scripts/qualite/lint_scripts.sh
end

title "ELK : fichier Compose valide"
# Valeurs factices : seule la forme du fichier est contrôlée, la pile n'est pas démarrée (essais : scripts/elk/elk_check.py).
export ELASTIC_PASSWORD=x KIBANA_PASSWORD=x LOGSTASH_PASSWORD=x KIBANA_ENCRYPTION_KEY=x
docker compose -f deploy/elk/compose.yaml config -q
# Les deux fichiers de la collecte à distance (adresses d'exemple, réservées à la documentation).
LOGSTASH_BIND=192.0.2.1 docker compose -f deploy/elk/compose.yaml -f deploy/elk/compose.remote.yaml config -q
ELK_ADDRESS=192.0.2.1 docker compose -f deploy/elk/compose.agent.yaml config -q
unset ELASTIC_PASSWORD KIBANA_PASSWORD LOGSTASH_PASSWORD KIBANA_ENCRYPTION_KEY
end

title "Ansible : syntaxe des playbooks et ansible-lint (environnement Python jetable)"
# Les outils sont installés à part, aux versions de deploy/ansible/requirements.txt : ils ne servent qu'à contrôler.
ansible_env=$(mktemp -d)
# Le trap remplace celui de lib_log.sh : il referme l'étape en échec et affiche le récapitulatif.
cleanup() {
  local status=$?
  log_finish "$status"
  rm -rf "$ansible_env"
}
trap cleanup EXIT
python3 -m venv "$ansible_env"
"$ansible_env/bin/pip" install --quiet --require-virtualenv -r deploy/ansible/requirements.txt
# Les collections vont dans le même dossier jetable (ANSIBLE_COLLECTIONS_PATH), pas dans ~/.ansible.
export ANSIBLE_COLLECTIONS_PATH="$ansible_env/collections"
# Ansible Galaxy est un service extérieur : il renvoie par moments des 502 ou une réponse incomplète (09/12/2026 : trois échecs de
# suite sur une branche dont le code ne changeait rien). Trois essais, avec une attente qui double ; au troisième échec, le job
# échoue pour de bon, avec la dernière erreur de Galaxy.
retry() {
  local attempt pause=15
  for attempt in 1 2 3; do
    if "$@"; then return 0; fi
    if [[ "$attempt" -lt 3 ]]; then
      echo "Essai $attempt sur 3 échoué, nouvel essai dans ${pause} s : $*" >&2
      sleep "$pause"
      pause=$((pause * 2))
    fi
  done
  return 1
}
retry "$ansible_env/bin/ansible-galaxy" collection install -r deploy/ansible/requirements.yml >/dev/null
(
  cd deploy/ansible
  export PATH="$ansible_env/bin:$PATH"
  for playbook in application.yml elk.yml elk_installer.yml elk_verifier.yml elk_rapport.yml journaux.yml journaux_eks.yml; do ansible-playbook --syntax-check "$playbook"; done
  ansible-lint
)
end

title "Terraform : mise en forme"
terraform fmt -check -recursive -diff deploy/terraform
end

title "Terraform poste et CI : validation et tests (fournisseurs simulés)"
# `-lockfile=readonly` : échec si les fournisseurs ne correspondent pas au fichier de verrouillage.
terraform -chdir=deploy/terraform/stacks/local/application init -backend=false -input=false -lockfile=readonly
terraform -chdir=deploy/terraform/stacks/local/application validate
terraform -chdir=deploy/terraform/stacks/local/application test
end

title "Terraform AWS : validation et tests (fournisseur simulé, sans compte ni ressource)"
terraform -chdir=deploy/terraform/aws init -backend=false -input=false -lockfile=readonly
terraform -chdir=deploy/terraform/aws validate
terraform -chdir=deploy/terraform/aws test

# Production éphémère : la partie permanente et la pile jetable.
for module in aws-production-base aws-production; do
  terraform -chdir="deploy/terraform/$module" init -backend=false -input=false -lockfile=readonly
  terraform -chdir="deploy/terraform/$module" validate
done
terraform -chdir=deploy/terraform/aws-production-base test
end

# Production sur EKS : le cluster, à état S3 (`-backend=false` : rien n'est lu chez AWS).
title "Terraform AWS EKS : validation et tests (fournisseur simulé)"
terraform -chdir=deploy/terraform/aws-eks init -backend=false -input=false -lockfile=readonly
terraform -chdir=deploy/terraform/aws-eks validate
terraform -chdir=deploy/terraform/aws-eks test
terraform -chdir=deploy/terraform/stacks/aws/eks-application init -backend=false -input=false -lockfile=readonly
terraform -chdir=deploy/terraform/stacks/aws/eks-application validate
terraform -chdir=deploy/terraform/stacks/aws/eks-application test
end

title "Terraform AWS-CI (rôle OIDC de la CI) : validation et tests (fournisseur simulé)"
terraform -chdir=deploy/terraform/aws-ci init -backend=false -input=false -lockfile=readonly
terraform -chdir=deploy/terraform/aws-ci validate
terraform -chdir=deploy/terraform/aws-ci test
end

title "Terraform ELK : validation et tests (fournisseur simulé)"
terraform -chdir=deploy/terraform/elk init -backend=false -input=false -lockfile=readonly
terraform -chdir=deploy/terraform/elk validate
terraform -chdir=deploy/terraform/elk test
end

for module in platform database application; do
  title "Terraform : tests du module $module (fournisseurs simulés, sans cluster)"
  terraform -chdir="deploy/terraform/modules/kubernetes/$module" init -backend=false -input=false
  terraform -chdir="deploy/terraform/modules/kubernetes/$module" test
  end
done
