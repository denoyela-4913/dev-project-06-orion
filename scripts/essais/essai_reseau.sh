#!/usr/bin/env bash
# But: vérifier sur un vrai cluster que la NetworkPolicy de la base est appliquée: le back la joint, le front non.
# Pourquoi un essai: Kubernetes accepte une NetworkPolicy même quand le réseau du cluster ne l'applique pas. La lire ne
# prouve rien, il faut tenter la connexion. La règle n'autorise vers la base que le back de la release, sur le port 5432.
#
# Les étapes, dans l'ordre (une seule qui n'a pas le résultat attendu arrête l'essai):
#
#   Étape | Depuis | Test                          | Attendu  | Ce que l'étape écarte
#   ------+--------+-------------------------------+----------+---------------------------------------------------------
#     1   | back   | connexion à <release>-db:5432 | réussit  | base arrêtée ou mauvais port
#     2   | front  | connexion à <release>-back    | réussit  | outil `nc`, réseau du pod ou `kubectl exec` en panne
#     3   | front  | résolution de <release>-db    | réussit  | nom de la base introuvable depuis le front
#     4   | front  | connexion à <release>-db:5432 | ÉCHOUE   | c'est l'essai: si elle réussit, la règle n'est pas appliquée
#     5   | back   | connexion à <release>-db:5432 | réussit  | base tombée entre l'étape 1 et le refus
#
# Pourquoi cet ordre:
#   - un refus (étape 4) ne prouve quelque chose que si tout le reste marche, car une panne produit le même refus;
#   - les étapes 1 et 5 encadrent le refus, avec la même adresse et le même port: la base répondait juste avant et juste
#     après. Reste le cas, très improbable, d'une panne brève commencée et finie entre ces deux étapes;
#   - les étapes 2 et 3 vérifient le côté qui doit être refusé: sans elles, un front incapable de se connecter à quoi que
#     ce soit, ou de trouver la base, passerait pour un front bloqué par la règle;
#   - l'étape 1 vient en premier: si la base ne répond pas, il n'y a rien à essayer.
# Usage: scripts/essais/essai_reseau.sh <espace de noms> [release]
set -euo pipefail

[[ $# -ge 1 ]] || { echo "Usage: $0 <espace de noms> [release]" >&2; exit 2; }
namespace=$1
release=${2:-microcrm}
database="$release-db"
port=5432
fail() { echo "ÉCHEC: $*" >&2; exit 1; }
from() {
  local component=$1
  shift
  kubectl -n "$namespace" exec "deployment/$release-$component" -- "$@" </dev/null >/dev/null 2>&1
}
reaches_database() { from "$1" nc -w 3 "$database" "$port"; }

echo "== Règles réseau de la base"
reaches_database back || fail "témoin: le back ne joint pas la base ($database:$port)"
from front nc -w 3 "$release-back" 8080 || fail "témoin: le front ne joint pas le back"
from front getent hosts "$database" || fail "témoin: le nom de la base n'est pas résolu depuis le front"
if reaches_database front; then fail "le front joint la base: la NetworkPolicy n'est pas appliquée"; fi
reaches_database back || fail "la base est tombée pendant l'essai: le refus opposé au front ne prouve rien"
echo "Le back joint la base, le front non."
