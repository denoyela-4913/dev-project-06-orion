#!/usr/bin/env python3
"""But: produire un trafic d'essai varié sur MicroCRM, pour éprouver les tableaux de bord. **Données d'essai** : rien
de ce trafic ne vient d'utilisateurs.

Fonctionnement: quatre clients, chacun dans son conteneur sur le réseau de l'application, donc avec sa propre adresse
IP, envoient en même temps pendant la durée demandée : visites, erreurs 404, écritures, et pour l'un d'eux des
écritures d'une origine étrangère, refusées (403). Les personnes créées sont fictives (domaine example.net) et
restent dans la base : à lancer sur un environnement d'essai.
Usage: elk_traffic.py           (application démarrée avec Compose)
Paramètres: APP_PROJECT (défaut microcrm-dev), TRAFFIC_SECONDS (défaut 150).
"""

import json
import os
import subprocess

import elk_check

SECONDS = int(os.environ.get("TRAFFIC_SECONDS", "150"))

# $1 : durée ; le reste est propre à chaque profil. Chaque tour attend une seconde.
LOOP = 'end=$(($(date +%s)+$1)); n=0; while [ "$(date +%s)" -lt "$end" ]; do n=$((n+1)); {body}; sleep 1; done; echo $n'
GET = "wget -q -O /dev/null http://front:8080{path} 2>/dev/null"
POST = ("wget -q -O /dev/null --header 'Content-Type: application/json' --header 'Origin: {origin}' "
        "--post-data '{data}' http://front:8080/api/persons 2>/dev/null")
PERSON = json.dumps({"firstName": "Essai", "lastName": "Trafic", "email": "essai@example.net"})

PROFILES = {
    "visiteur": "; ".join([GET.format(path="/")] * 2 + [GET.format(path="/api/persons"),
                                                        GET.format(path="/api/organizations")]),
    "lecteur": "; ".join([GET.format(path="/api/organizations"), GET.format(path="/api/persons/1")]),
    "redacteur": "; ".join([GET.format(path="/api/persons"),
                            POST.format(origin="http://front:8080", data=PERSON)]),
    # Origine étrangère (403) et recherche de pages inexistantes (404) : de quoi remplir la vue sécurité.
    "suspect": "; ".join([POST.format(origin="http://ailleurs.example", data=PERSON),
                          GET.format(path="/api/admin"), GET.format(path="/api/persons/999999")] * 2),
}


def main():
    front = elk_check.container(elk_check.APP_PROJECT, "front")
    inspect = json.loads(elk_check.run("docker", "inspect", front).stdout)[0]
    network = next(iter(inspect["NetworkSettings"]["Networks"]))
    running = {}
    for name, body in PROFILES.items():
        running[name] = subprocess.Popen(
            ["docker", "run", "--rm", "--log-driver", "none", "--network", network, *elk_check.TEST_LABELS,
             "--entrypoint", "sh", inspect["Config"]["Image"], "-c",
             "hostname -i; " + LOOP.replace("{body}", body), "sh", str(SECONDS)],
            stdout=subprocess.PIPE, text=True)
    failed = []
    for name, process in running.items():
        output = process.communicate(timeout=SECONDS + 120)[0].split()
        if process.returncode != 0 or len(output) != 2:
            failed.append(name)
        else:
            print(f"{name} : adresse {output[0]}, {output[1]} tours")
    if failed:
        raise SystemExit(f"ÉCHEC: profils en échec : {failed}")


if __name__ == "__main__":
    main()
