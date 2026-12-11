#!/usr/bin/env bash
# But: piloter la pile ELK (deploy/elk), projet Compose séparé de l'application.
# Fonctionnement: au premier démarrage, crée les mots de passe (deploy/elk/.env) et les certificats TLS
# (deploy/elk/certs), non suivis par Git. Démarre Elasticsearch, crée comptes, conservation et modèles d'index
# (scripts/elk/elk_setup.py), puis Logstash, Kibana et Filebeat.
# Usage: scripts/elk/elk.sh <commande>
#   start             met en place et démarre la pile (relançable sans risque)
#   stop              arrête la pile ; les données sont gardées
#   destroy           arrête la pile et supprime ses volumes ; mots de passe et certificats sont gardés
#   status | logs     état des services | journaux (ex. logs -f logstash)
#   init              mots de passe et certificats seulement, sans Docker
#   sign-agent        certificat client d'un Filebeat d'une autre machine (demande sur l'entrée, certificat sur la sortie)
#   dora [--index]    métriques DORA depuis l'historique GitHub (gh connecté, tags à jour) ;
#                     --index les envoie dans Elasticsearch
#   export            copie journaux, mesures DORA et tableaux de bord dans ../elk-archives/local/<date>/ (hors du
#                     dépôt : les journaux contiennent des adresses IP)
#   import <dossier>  remet une telle archive, d'ici ou d'AWS, dans l'ELK démarré ; relançable
# Paramètres: ELK_PROJECT (nom du projet Compose, défaut microcrm-elk), ES_PORT (9200), KIBANA_PORT (5601),
# DOCKER_CONTAINERS_DIR (dossier des journaux de Docker, défaut /var/lib/docker/containers), ELK_ARCHIVE_DIR (dossier
# des archives, défaut ../elk-archives), LOGSTASH_BIND (adresse où
# publier le port 5044 pour un Filebeat distant ; vide : non publié).
set -euo pipefail

usage() { echo "Usage: $0 <start|stop|destroy|status|logs|init|sign-agent|dora|export|import> [options]" >&2; exit 2; }
[[ $# -ge 1 ]] || usage
command_name=$1
shift

root="$(cd "$(dirname "$0")/../.." && pwd)"
elk="$root/deploy/elk"
certs="$elk/certs"
staging="$root/artifacts/elk-archive" # chemin fixe lu et écrit par elk_archive.py

secret() { openssl rand -hex 24; }

init_secrets() {
  [[ -f "$elk/.env" ]] && return
  local name
  # Lisible par son seul propriétaire, dès sa création.
  (
    umask 077
    for name in ELASTIC KIBANA LOGSTASH VIEWER DIRECTION DORA; do
      echo "${name}_PASSWORD=$(secret)"
    done > "$elk/.env"
    echo "KIBANA_ENCRYPTION_KEY=$(secret)" >> "$elk/.env"
  )
  echo "Mots de passe créés : deploy/elk/.env"
}

# Signe par l'autorité de cette installation la demande lue sur l'entrée ; écrit le certificat sur la sortie.
# sign <usage> <noms>. Les extensions demandées par la requête sont ignorées : seules celles-ci sont posées.
sign() {
  openssl x509 -req -CA "$certs/ca/ca.crt" -CAkey "$certs/ca/ca.key" -CAcreateserial -days 397 -sha256 \
    -extfile <(printf '%s\n' \
      "basicConstraints=critical,CA:FALSE" "keyUsage=critical,digitalSignature,keyEncipherment" \
      "extendedKeyUsage=$1" "subjectAltName=$2" "authorityKeyIdentifier=keyid,issuer") 2>/dev/null
}

# certificate <service> <usage: serverAuth|clientAuth|serverAuth,clientAuth> <noms>
certificate() {
  local name=$1 usage_list=$2 names=$3 dir="$certs/$1"
  mkdir -p "$dir"
  # `genpkey` écrit une clé au format PKCS#8, le seul qu'accepte Logstash.
  openssl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$dir/node.key"
  openssl req -new -key "$dir/node.key" -subj "/CN=$name" -out "$dir/node.csr"
  sign "$usage_list" "$names" <"$dir/node.csr" >"$dir/node.crt"
  rm "$dir/node.csr"
  cp "$certs/ca/ca.crt" "$dir/ca.crt"
  # Lisibles par l'utilisateur du conteneur. Sur le poste, le dossier certs/ (0700) en ferme l'accès aux autres.
  chmod 755 "$dir"
  chmod 644 "$dir"/*
}

init_certificates() {
  [[ -f "$certs/complete" ]] && return
  rm -rf "$certs"
  mkdir -m 700 "$certs"
  mkdir -m 700 "$certs/ca"
  # Autorité propre à cette installation. Sa clé n'est montée dans aucun conteneur.
  openssl req -x509 -newkey rsa:3072 -noenc -sha256 -days 825 -subj "/CN=MicroCRM ELK (autorité locale)" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -keyout "$certs/ca/ca.key" -out "$certs/ca/ca.crt" 2>/dev/null
  chmod 600 "$certs/ca/ca.key"
  certificate elasticsearch serverAuth,clientAuth DNS:elasticsearch,DNS:localhost,IP:127.0.0.1
  certificate logstash serverAuth DNS:logstash
  certificate kibana serverAuth DNS:kibana,DNS:localhost,IP:127.0.0.1
  certificate filebeat clientAuth DNS:filebeat
  touch "$certs/complete"
  echo "Certificats créés : deploy/elk/certs (autorité : deploy/elk/certs/ca/ca.crt)"
}

compose() {
  local files=(-f "$elk/compose.yaml")
  if [[ -n "${LOGSTASH_BIND:-}" ]]; then files+=(-f "$elk/compose.remote.yaml"); fi
  docker compose -p "${ELK_PROJECT:-microcrm-elk}" --env-file "$elk/.env" "${files[@]}" "$@"
}

case $command_name in
  init)
    init_secrets
    init_certificates
    ;;
  start)
    init_secrets
    init_certificates
    compose up -d --wait --wait-timeout 300 elasticsearch
    python3 "$root/scripts/elk/elk_setup.py" elasticsearch
    compose up -d --wait --wait-timeout 600
    python3 "$root/scripts/elk/elk_setup.py" kibana
    echo "ELK prêt : https://localhost:${KIBANA_PORT:-5601} (comptes et mots de passe : deploy/elk/.env)"
    ;;
  # Certificat client d'un Filebeat d'une autre machine : demande sur l'entrée, certificat sur la sortie. Sa clé reste
  # là-bas. Après `init`, sur la machine qui détient l'autorité.
  sign-agent)
    [[ -f "$certs/complete" ]] || { echo "ÉCHEC: lancer d'abord elk.sh init" >&2; exit 1; }
    sign clientAuth DNS:filebeat
    ;;
  stop) compose down ;;
  destroy) compose down -v ;;
  status) compose ps ;;
  logs) compose logs "$@" ;;
  dora) python3 "$root/scripts/elk/dora_collect.py" "$@" ;;
  export)
    destination="${ELK_ARCHIVE_DIR:-$root/../elk-archives}/local/$(date -u +%Y%m%dT%H%M%SZ)"
    rm -rf "$staging"
    python3 "$root/scripts/elk/elk_archive.py" export
    (umask 077 && mkdir -p "$destination" && cp "$staging"/* "$destination/")
    rm -rf "$staging"
    echo "Archive : $(cd "$destination" && pwd) (contient des adresses IP : ne pas publier)"
    ;;
  import)
    [[ $# -eq 1 && -f "$1/manifest.json" ]] || { echo "ÉCHEC: donner le dossier d'une archive (manifest.json)" >&2; exit 2; }
    rm -rf "$staging"
    (umask 077 && mkdir -p "$staging" && cp "$1"/* "$staging/")
    python3 "$root/scripts/elk/elk_archive.py" import
    rm -rf "$staging"
    ;;
  *) usage ;;
esac
