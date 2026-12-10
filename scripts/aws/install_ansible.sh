#!/usr/bin/env bash
# But: installer Ansible, ses modules AWS et ses collections aux versions fixées par le dépôt, dans un environnement
# Python à part (rien n'est installé sur le système). Sert au poste et au workflow staging-aws.
# Usage: scripts/aws/install_ansible.sh     (rejouable)
# Paramètres: ANSIBLE_VENV (défaut : ~/.cache/orion-ansible).
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
venv=${ANSIBLE_VENV:-$HOME/.cache/orion-ansible}

# Ansible Galaxy renvoie par moments des 502 ou une réponse incomplète : trois essais, avec une attente qui double.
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

python3 -m venv "$venv"
retry "$venv/bin/pip" install --quiet --require-virtualenv -r "$root/deploy/ansible/requirements.txt"
retry "$venv/bin/ansible-galaxy" collection install -r "$root/deploy/ansible/requirements.yml" -p "$venv/collections"
