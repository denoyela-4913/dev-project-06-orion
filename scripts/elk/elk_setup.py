#!/usr/bin/env python3
"""But: préparer la pile ELK, une fois démarrée : comptes à droits limités, conservation, modèles d'index et vues de
données. Relançable : chaque réglage est réécrit à l'identique.

Usage (lancé par scripts/elk/elk.sh start) :
  elk_setup.py elasticsearch   conservation (ILM), modèle d'index, index DORA, rôles et comptes
  elk_setup.py kibana          droits, vues de données et tableaux de bord dans Kibana
Aucun mot de passe n'est affiché. Les comptes sont décrits dans deploy/elk/README.md.
"""

import json
import sys
import time
import uuid

import elk_client as client
import elk_dashboards

# Droits sur les données, par rôle. Un compte par usage, avec le minimum.
INDEX_ROLES = {
    # Logstash : écrire de nouveaux événements, rien lire, rien modifier.
    "microcrm_logs_write": [{"names": ["logs-microcrm.*"], "privileges": ["auto_configure", "create_doc"]}],
    # Collecte DORA : écrire les mesures (une nouvelle collecte remplace les mêmes identifiants).
    "microcrm_dora_write": [{"names": ["dora-microcrm"], "privileges": ["index"]}],
}
# Rôles de consultation, créés par Kibana : lecture des données et des tableaux de bord, aucune écriture.
READER_ROLES = {
    # Exploitation et sécurité : journaux (avec les adresses IP) et métriques DORA.
    "microcrm_viewer": ["logs-microcrm.*", "dora-microcrm"],
    # Pilotage : métriques DORA seulement, donc aucune adresse IP.
    "microcrm_dora_read": ["dora-microcrm"],
}
DATA_VIEWS = (
    ("microcrm-logs", "logs-microcrm.*", "Journaux MicroCRM"),
    ("microcrm-dora", "dora-microcrm", "Mesures DORA"),
)
# compte : (rôles, variable de son mot de passe dans deploy/elk/.env)
USERS = {
    "microcrm_logstash": (["microcrm_logs_write", "microcrm_monitor"], "LOGSTASH_PASSWORD"),
    "microcrm_dora": (["microcrm_dora_write"], "DORA_PASSWORD"),
    "microcrm_viewer": (["microcrm_viewer"], "VIEWER_PASSWORD"),
    "microcrm_direction": (["microcrm_dora_read"], "DIRECTION_PASSWORD"),
}


def definition(name):
    return json.loads((client.ELK / "elasticsearch" / name).read_text())


def wait_until_authenticated(password, attempts=60, delay=3, request=client.request, sleep=time.sleep):
    """Attend que l'authentification fonctionne : le contrôle de santé du conteneur répond dès le 401, donc avant que
    l'index de sécurité (.security-7) soit alloué. Sur une machine neuve (essai AWS du 07/12/2026), le premier appel
    recevait un 503 « unavailable_shards_exception » et la mise en place s'arrêtait."""
    status = None
    for _ in range(attempts):
        status, _ = request(client.elasticsearch_url() + "/_security/_authenticate", "elastic", password, timeout=15)
        if status == 200:
            return
        sleep(delay)
    raise SystemExit(f"ÉCHEC: l'authentification d'Elasticsearch ne répond pas après {attempts * delay} s (dernier code {status})")


def setup_elasticsearch():
    env = client.secrets()
    wait_until_authenticated(env["ELASTIC_PASSWORD"])

    def call(method, path, body=None, *codes, what):
        result = client.request(client.elasticsearch_url() + path, "elastic", env["ELASTIC_PASSWORD"], method, body)
        return client.expect(result, *codes, what=what)

    call("PUT", "/_ilm/policy/microcrm-logs", definition("ilm-logs.json"), what="conservation (ILM)")
    call("PUT", "/_index_template/logs-microcrm", definition("template-logs.json"), what="modèle d'index")
    status, _ = client.request(client.elasticsearch_url() + "/dora-microcrm", "elastic", env["ELASTIC_PASSWORD"])
    if status == 404:
        call("PUT", "/dora-microcrm", definition("index-dora.json"), what="index DORA")
    call("POST", "/_security/user/kibana_system/_password", {"password": env["KIBANA_PASSWORD"]},
         what="mot de passe de kibana_system")
    # `monitor` : Logstash lit la version et la licence d'Elasticsearch avant d'écrire.
    call("PUT", "/_security/role/microcrm_monitor", {"cluster": ["monitor"]}, what="rôle microcrm_monitor")
    for role, indices in INDEX_ROLES.items():
        call("PUT", f"/_security/role/{role}", {"indices": indices}, what=f"rôle {role}")
    for user, (roles, variable) in USERS.items():
        call("PUT", f"/_security/user/{user}", {"password": env[variable], "roles": roles}, what=f"compte {user}")
    print("Elasticsearch : conservation, modèle d'index, rôles et comptes en place.")


def setup_kibana():
    env = client.secrets()
    for role, indices in READER_ROLES.items():
        result = client.request(client.kibana_url() + f"/api/security/role/{role}", "elastic",
                                env["ELASTIC_PASSWORD"], "PUT", {
                                    "elasticsearch": {"indices": [
                                        {"names": indices, "privileges": ["read", "view_index_metadata"]}]},
                                    "kibana": [{"base": ["read"], "spaces": ["default"]}],
                                }, {"kbn-xsrf": "true"})
        client.expect(result, 200, 204, what=f"rôle {role}")
    # Vues de données, pour consulter les journaux dans Discover sans réglage à la main.
    for identifier, title, name in DATA_VIEWS:
        result = client.request(client.kibana_url() + "/api/data_views/data_view", "elastic", env["ELASTIC_PASSWORD"],
                                "POST", {"override": True, "data_view": {
                                    "id": identifier, "title": title, "name": name, "timeFieldName": "@timestamp"}},
                                {"kbn-xsrf": "true"})
        client.expect(result, what=f"vue de données {name}")
    boundary = uuid.uuid4().hex
    body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"microcrm.ndjson\"\r\n"
            f"Content-Type: application/ndjson\r\n\r\n{elk_dashboards.ndjson()}\r\n--{boundary}--\r\n").encode()
    result = client.request(client.kibana_url() + "/api/saved_objects/_import?overwrite=true", "elastic",
                            env["ELASTIC_PASSWORD"], "POST", body,
                            {"kbn-xsrf": "true", "Content-Type": f"multipart/form-data; boundary={boundary}"})
    imported = client.expect(result, what="import des tableaux de bord")
    if not imported.get("success"):
        raise SystemExit(f"ÉCHEC: import des tableaux de bord : {json.dumps(imported.get('errors'))[:1500]}")
    print(f"Kibana : droits, vues de données et tableaux de bord en place ({imported['successCount']} objets).")


if __name__ == "__main__":
    actions = {"elasticsearch": setup_elasticsearch, "kibana": setup_kibana}
    if len(sys.argv) != 2 or sys.argv[1] not in actions:
        raise SystemExit("Usage: elk_setup.py <elasticsearch|kibana>")
    actions[sys.argv[1]]()
