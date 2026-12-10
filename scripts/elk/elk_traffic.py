#!/usr/bin/env python3
"""But: produire un trafic d'essai varié sur MicroCRM, pour éprouver les tableaux de bord. **Données d'essai** : rien
de ce trafic ne vient d'utilisateurs.

Fonctionnement: quatre clients, chacun dans son conteneur sur le réseau de l'application, donc avec sa propre adresse
IP, envoient en même temps pendant la durée demandée : visites, erreurs 404, écritures, et pour l'un d'eux des
écritures d'une origine étrangère, refusées (403). Les personnes créées sont fictives (domaine example.net) et
restent dans la base : à lancer sur un environnement d'essai.
Usage: elk_traffic.py [URL du front, défaut http://localhost:4280]   (application démarrée avec Compose)
Paramètres: APP_PROJECT (défaut microcrm-dev), TRAFFIC_SECONDS (défaut 150).
"""

import json
import os
import subprocess
import sys

import elk_app

SECONDS = int(os.environ.get("TRAFFIC_SECONDS", "150"))

# $1 : durée ; le reste est propre à chaque profil. Chaque tour attend une seconde. `req` et $B : elk_app.py.
LOOP = 'end=$(($(date +%s)+$1)); n=0; while [ "$(date +%s)" -lt "$end" ]; do n=$((n+1)); {body}; sleep 1; done; echo $n'
GET = 'req "$B{path}" || true'
POST = ('req -H "Content-Type: application/json" -H "Origin: {origin}" --data \'{data}\' "$B/api/persons" || true')
PERSON = json.dumps({"firstName": "Essai", "lastName": "Trafic", "email": "essai@example.net"})

PROFILES = {
    "visiteur": "; ".join([GET.format(path="/")] * 2 + [GET.format(path="/api/persons"),
                                                        GET.format(path="/api/organizations")]),
    "lecteur": "; ".join([GET.format(path="/api/organizations"), GET.format(path="/api/persons/1")]),
    # Même origine que l'application : l'écriture est acceptée.
    "redacteur": "; ".join([GET.format(path="/api/persons"), POST.format(origin="$B", data=PERSON)]),
    # Origine étrangère (403) et recherche de pages inexistantes (404) : de quoi remplir la vue sécurité.
    "suspect": "; ".join([POST.format(origin="http://ailleurs.example", data=PERSON),
                          GET.format(path="/api/admin"), GET.format(path="/api/persons/999999")] * 2),
}


def main():
    front_url = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:4280"
    running = {}
    for name, body in PROFILES.items():
        command = elk_app.client_command(
            front_url, elk_app.OWN_ADDRESS + "; " + LOOP.replace("{body}", body), str(SECONDS))
        running[name] = subprocess.Popen(command, stdout=subprocess.PIPE, text=True)
    failed = []
    for name, process in running.items():
        output = process.communicate(timeout=SECONDS + 180)[0].split()
        if process.returncode != 0 or len(output) != 2:
            failed.append(name)
        else:
            print(f"{name} : adresse {output[0]}, {output[1]} tours")
    if failed:
        raise SystemExit(f"ÉCHEC: profils en échec : {failed}")


if __name__ == "__main__":
    main()
