# shellcheck shell=bash
# Fonctions communes aux essais des scripts développeur, ci/dev-*.sh (à inclure avec `.`, pas à exécuter).

# shellcheck source=../lib/lib_log.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/lib_log.sh"

# refuses <message attendu> <commande...> : la commande doit échouer ET le dire. Un échec pour une autre raison
# (outil absent, faute de frappe) ne compte pas comme un refus.
refuses() {
  local expected=$1 output
  shift
  if output=$("$@" 2>&1); then fail "commande acceptée alors qu'elle devait être refusée : $*"; fi
  grep -qF -- "$expected" <<<"$output" || fail "refus sans « $expected » : $output"
  pass "refusé : $expected"
}

# add_person <URL de l'API> <adresse électronique> [origine] : crée une personne témoin et affiche son identifiant.
# `--insecure` : en HTTPS local, le certificat vient de l'autorité interne de Caddy.
add_person() {
  local api=$1 email=$2 origin=${3:-} created id headers=(-H 'Content-Type: application/json')
  if [[ -n $origin ]]; then headers+=(-H "Origin: $origin"); fi
  created=$(curl --silent --show-error --fail --insecure --max-time 10 "${headers[@]}" \
    -d "{\"firstName\":\"Temoin\",\"lastName\":\"Essai\",\"email\":\"$email\"}" "$api/persons") ||
    fail "création de la personne témoin ($api)"
  id=$(sed -n 's/.*"id" *: *\([0-9][0-9]*\).*/\1/p' <<<"$created" | head -n 1)
  [[ -n $id ]] || fail "identifiant absent de la réponse de création"
  echo "$id"
}

# has_person <URL de l'API> <identifiant> <adresse électronique> : la personne témoin existe toujours.
has_person() {
  local found
  found=$(curl --silent --show-error --fail --insecure --max-time 10 "$1/persons/$2") ||
    fail "donnée perdue : personne $2 absente ($1)"
  grep -qF -- "$3" <<<"$found" || fail "donnée perdue : la personne $2 n'est plus $3"
  pass "la donnée témoin est conservée"
}
