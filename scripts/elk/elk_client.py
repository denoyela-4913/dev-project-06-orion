"""Appels HTTPS à Elasticsearch et Kibana pour les scripts d'ELK. Bibliothèque standard seule.

Le certificat est toujours vérifié, avec l'autorité créée par scripts/elk/elk.sh. Les chemins sont fixes : aucun ne vient
de la ligne de commande.
"""

import base64
import json
import os
import ssl
import urllib.error
import urllib.request
import uuid
from pathlib import Path

ELK = Path(__file__).resolve().parents[2] / "deploy" / "elk"
CA_FILE = ELK / "certs" / "ca" / "ca.crt"


def read_env(text):
    """Lignes NOM=valeur ; les commentaires et les lignes vides sont ignorés."""
    values = {}
    for line in text.splitlines():
        if line and not line.startswith("#") and "=" in line:
            name, value = line.split("=", 1)
            values[name] = value
    return values


def secrets():
    return read_env((ELK / ".env").read_text())


def elasticsearch_url():
    return f"https://localhost:{os.environ.get('ES_PORT', '9200')}"


def kibana_url():
    return f"https://localhost:{os.environ.get('KIBANA_PORT', '5601')}"


def request(url, user=None, password=None, method="GET", body=None, headers=None, timeout=60):
    """Retourne (code HTTP, corps décodé). Un code d'erreur HTTP n'est pas une exception.

    `body` : dictionnaire ou liste envoyés en JSON, ou octets envoyés tels quels.
    """
    headers = dict(headers or {})
    if isinstance(body, (dict, list)):
        body = json.dumps(body).encode()
        headers.setdefault("Content-Type", "application/json")
    if user:
        headers["Authorization"] = "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode()
    context = ssl.create_default_context(cafile=str(CA_FILE))
    call = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(call, context=context, timeout=timeout) as response:
            status, raw = response.status, response.read()
    except urllib.error.HTTPError as error:
        status, raw = error.code, error.read()
    text = raw.decode(errors="replace")
    try:
        return status, json.loads(text)
    except ValueError:
        return status, text


def expect(result, *codes, what):
    status, body = result
    if status not in (codes or (200,)):
        raise SystemExit(f"ÉCHEC: {what} : code {status} : {str(body)[:500]}")
    return body


def saved_objects_form(ndjson):
    """Corps et en-têtes de l'import d'objets Kibana (/api/saved_objects/_import), qui attend un fichier envoyé."""
    boundary = uuid.uuid4().hex
    body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"microcrm.ndjson\"\r\n"
            f"Content-Type: application/ndjson\r\n\r\n{ndjson}\r\n--{boundary}--\r\n").encode()
    return body, {"kbn-xsrf": "true", "Content-Type": f"multipart/form-data; boundary={boundary}"}
