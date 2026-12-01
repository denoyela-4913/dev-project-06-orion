"""Accès à l'application MicroCRM pour les essais d'ELK, en dev (HTTP) comme en staging (HTTPS).

En staging, le front présente un certificat de l'autorité interne de Caddy. Elle est lue dans le conteneur du front et
déclarée comme seule autorité de confiance : le certificat est vérifié, jamais ignoré.

Les clients « sur le réseau de l'application » sont des conteneurs avec leur propre adresse IP. Ils utilisent le curl
de l'image d'Elasticsearch, déjà présente, qui sait vérifier ce certificat et joindre `front` sous le nom servi.
"""

import json
import os
import re
import subprocess
from pathlib import Path

APP_PROJECT = os.environ.get("APP_PROJECT", "microcrm-dev")
# Les conteneurs d'essai ne doivent pas être pris pour le front : certains partent de son image, étiquettes comprises.
TEST_LABELS = ("--label", "com.docker.compose.project=elk-essai", "--label", "com.docker.compose.service=essai")
CADDY_ROOT = "/home/app/.local/share/caddy/pki/authorities/local/root.crt"
COMPOSE = Path(__file__).resolve().parent.parent / "deploy" / "elk" / "compose.yaml"


def docker(*arguments):
    result = subprocess.run(["docker", *arguments], capture_output=True, text=True, timeout=300)
    if result.returncode != 0:
        raise RuntimeError(f"docker {' '.join(arguments[:3])} : {result.stderr[-400:]}")
    return result.stdout


def front_container():
    found = docker("ps", "-aq", "--filter", f"label=com.docker.compose.project={APP_PROJECT}",
                   "--filter", "label=com.docker.compose.service=front").split()
    if not found:
        raise RuntimeError(f"front du projet {APP_PROJECT} introuvable")
    return found[0]


def authority(front_url):
    """Autorité du certificat du front (texte PEM) si l'adresse est en HTTPS, sinon None."""
    if not front_url.startswith("https://"):
        return None
    return docker("exec", front_container(), "cat", CADDY_ROOT)


def client_image():
    return re.search(r"image: (docker\.elastic\.co/elasticsearch/\S+)", COMPOSE.read_text()).group(1)


def client_setup(secure):
    """Début de script d'un conteneur client : définit $B (base des URL) et la fonction `req` (curl)."""
    if secure:
        # Le nom servi en staging est `localhost` : la connexion va à `front`, le certificat est vérifié pour ce nom.
        return ('printf "%s\\n" "$CA" >/tmp/ca.pem; B=https://localhost; '
                'req() { curl -s -o /dev/null --max-time 15 --cacert /tmp/ca.pem '
                '--connect-to localhost:443:front:443 "$@"; }; ')
    return 'B=http://front:8080; req() { curl -s -o /dev/null --max-time 15 "$@"; }; '


# Adresse IPv4 du conteneur, lue dans son fichier hosts.
OWN_ADDRESS = 'grep -w "$(cat /etc/hostname)" /etc/hosts | grep -v "^::" | head -n 1 | cut -f 1'


def client_command(front_url, script, *arguments):
    """Commande `docker run` d'un client sur le réseau de l'application ; `script` utilise $B et req."""
    secure = front_url.startswith("https://")
    inspect = json.loads(docker("inspect", front_container()))[0]
    network = next(iter(inspect["NetworkSettings"]["Networks"]))
    environment = ["--env", f"CA={authority(front_url)}"] if secure else []
    return ["docker", "run", "--rm", "--log-driver", "none", "--network", network, *TEST_LABELS, *environment,
            "--entrypoint", "sh", client_image(), "-c", client_setup(secure) + script, "sh", *arguments]
