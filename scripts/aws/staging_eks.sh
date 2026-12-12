#!/usr/bin/env bash
# But: répéter sur AWS, avec un cluster EKS jetable, ce que fait la mise en production : créer le cluster, y installer la
# version avec les empreintes de sa release, reprendre une sauvegarde, vérifier, puis tout détruire. Réussie, la répétition
# pose le statut « staging-aws » sur le commit de la version : eks_aws.sh n'ouvre la production qu'avec lui.
# Ce que seul AWS montre : les droits du rôle de la CI, la création du cluster, des volumes EBS et du réseau (vpc-cni et ses
# NetworkPolicy), les images tirées de GHCR par empreinte, la donnée qui survit sur un volume EBS, la destruction sans reste.
# Ce que le job `staging` de la CI prouve déjà sur kind, et que cette répétition ne refait pas : montée de version, rollback.
# Usage (depuis la racine du dépôt, après `aws login`) :
#   scripts/aws/staging_eks.sh all [version]   tout le cycle ; détruit à la fin, même après un échec (KEEP=1 pour garder)
#   scripts/aws/staging_eks.sh plan            montre ce que le cluster créerait ; ne crée rien
#   scripts/aws/staging_eks.sh destroy         détruit tout et vérifie qu'il ne reste ni cluster ni volume
# Le cluster est FACTURÉ tant que `destroy` n'a pas réussi (compter 40 minutes de cycle).
# Paramètres: TO_VERSION ou l'argument (défaut : la release la plus récente, pré-version comprise), KEEP, AWS_PROFILE.
# Séparation d'avec la production : tout porte le nom microcrm-eks-staging (cluster, seaux, rôles, états Terraform).
set -euo pipefail

export EKS_ENV=staging
# shellcheck source=aws/eks_aws.sh
. "$(dirname "${BASH_SOURCE[0]}")/eks_aws.sh"

# Une adresse par essai : la copie de session restaurée peut contenir le témoin d'un essai précédent, qui ferait croire
# que l'effacement n'a pas eu lieu (échec du 12/12/2026). Domaine réservé aux exemples (RFC 2606).
witness=temoin-staging-aws-$(date +%s)-$$@example.org
witness_port=18081
version=""
current_step=préparation

# api <arguments de curl> : à travers un port-forward ouvert le temps de l'appel.
api() {
  local forward status=0
  kubectl -n "$namespace" port-forward service/microcrm-front "$witness_port:80" >/dev/null 2>&1 &
  forward=$!
  curl --silent --show-error --fail --retry 20 --retry-connrefused --retry-delay 1 "$@" || status=$?
  kill "$forward" 2>/dev/null || true
  wait "$forward" 2>/dev/null || true
  return $status
}

persons() { api "http://localhost:$witness_port/api/persons?size=1000"; }

# Numéro de la donnée témoin dans l'API (vide si elle est absente).
witness_id() {
  WITNESS=$witness python3 -c '
import json, os, sys
for person in json.load(sys.stdin).get("_embedded", {}).get("persons", []):
    if person.get("email") == os.environ["WITNESS"]:
        print(person["_links"]["self"]["href"].rsplit("/", 1)[1])
        break
' <<<"$(persons)"
}

# Une donnée écrite, sauvegardée, effacée, puis reprise de la sauvegarde : la base tient sur son volume EBS et la reprise
# fonctionne avec les droits et le réseau d'AWS.
witness_round_trip() {
  local folder dump id
  current_step="donnée témoin"
  api -X POST -H 'Content-Type: application/json' -o /dev/null \
    -d "{\"firstName\":\"Temoin\",\"lastName\":\"Staging\",\"email\":\"$witness\"}" "http://localhost:$witness_port/api/persons"
  [[ -n "$(witness_id)" ]] || fail "la donnée témoin n'a pas été enregistrée"
  log "donnée témoin écrite"
  current_step="sauvegarde de la base"
  folder=$(mktemp -d)
  db_backup "$folder" || { rm -rf "$folder"; fail "sauvegarde de la base"; }
  dump=$(find "$folder" -name '*.dump' -size +0 | head -n 1)
  [[ -n "$dump" ]] || { rm -rf "$folder"; fail "aucune sauvegarde écrite"; }
  current_step="effacement puis reprise"
  id=$(witness_id)
  api -X DELETE -o /dev/null "http://localhost:$witness_port/api/persons/$id"
  [[ -z "$(witness_id)" ]] || fail "la donnée témoin n'a pas été effacée : l'essai ne prouverait rien"
  db_restore "$dump"
  rm -rf "$folder"
  [[ -n "$(witness_id)" ]] || fail "la donnée témoin n'est pas revenue avec la sauvegarde"
  log "OK: la donnée témoin est revenue avec la sauvegarde"
}

# Statut posé sur le commit de la version : eks_aws.sh n'ouvre la production que pour les versions qui l'ont.
record_success() {
  local sha
  if ! sha=$(github api "repos/{owner}/{repo}/commits/$version" --jq .sha) ||
    ! github api -X POST "repos/{owner}/{repo}/statuses/$sha" -f state=success -f context=staging-aws \
      -f "description=installée et sauvegardée puis reprise sur un cluster EKS jetable" >/dev/null; then
    log "ATTENTION : statut staging-aws de $version non enregistré, la production le refusera"
    return 1
  fi
  log "statut staging-aws posé sur $version"
}

cmd_destroy() { cmd_stop --sans-sauvegarde; }

# Fin du cycle : détruit même après un échec ou Ctrl+C, sauf demande contraire.
end_of_cycle() {
  local status=$? destroyed failed_step=$current_step
  trap - EXIT
  trap '' INT TERM # un second Ctrl+C ne doit pas couper la destruction
  if [[ "${KEEP:-0}" == 1 ]]; then
    log "KEEP=1 : le cluster reste en place et il est FACTURÉ. Pour l'arrêter : $0 destroy"
  else
    # Pas de `cmd_destroy || …` : `set -e` serait désactivé dans toute la destruction.
    set +e
    (
      set -e
      cmd_destroy
    )
    destroyed=$?
    set -e
    if [[ $destroyed -ne 0 ]]; then status=1; fi
  fi
  if [[ $status -eq 0 ]]; then
    log "RÉSULTAT : réussi, version $version"
    record_success || status=1
  else
    log "RÉSULTAT : ÉCHEC pendant « $failed_step » (voir les traces ci-dessus)"
  fi
  log "journal : $journal"
  exit "$status"
}

cmd_all() {
  version=${1:-${TO_VERSION:-}}
  # Avant le piège de fin : un refus ne doit rien détruire.
  credentials
  [[ -z "$(cluster)" ]] || fail "le cluster $name existe déjà (staging ouvert à la main ?) : « $0 destroy » le détruit"
  if [[ -z "$version" ]]; then version=$(github release list --limit 1 --json tagName --jq '.[0].tagName'); fi
  [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "version attendue : vX.Y.Z (reçu « $version »)"
  trap end_of_cycle EXIT
  # Sans code d'erreur explicite, un cycle interrompu serait annoncé « réussi ».
  trap 'exit 130' INT
  trap 'exit 143' TERM
  step "Répétition sur EKS : version $version"
  current_step="création du cluster et installation"
  cmd_start "$version"
  witness_round_trip
  current_step="destruction"
}

main() {
  local command=${1:-}
  case $command in
    all | plan | destroy) ;;
    *)
      echo "Usage: $0 <all [version]|plan|destroy>" >&2
      exit 2
      ;;
  esac
  shift
  check_tools
  open_journal "$command"
  "cmd_$command" "$@"
}

# Rien n'est lancé quand le fichier est sourcé (tests : scripts/tests/test_staging_eks.py).
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
