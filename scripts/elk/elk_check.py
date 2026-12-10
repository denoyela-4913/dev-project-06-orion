#!/usr/bin/env python3
"""But: éprouver la pile ELK en marche avec l'application MicroCRM, et mesurer ce qu'elle fait.

Usage: elk_check.py <URL du front>        (pile démarrée par scripts/elk/elk.sh start ; application déployée avec Compose)
Le front peut être en HTTP (dev) ou en HTTPS (staging, certificat vérifié).
Paramètres: APP_PROJECT (projet Compose de l'application, défaut microcrm-dev), ELK_PROJECT (défaut microcrm-elk),
ELK_LOAD (requêtes de l'essai de charge, défaut 2000).
Sortie: un rapport Markdown sur la sortie standard, et les mêmes résultats dans artifacts/elk/report.json.
Code de sortie 1 si un test échoue. Logstash est arrêté puis relancé pendant l'essai de reprise.

Chaque refus attendu a son témoin positif : une pile muette ne doit pas réussir.
"""

import json
import os
import socket
import ssl
import statistics
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

import elk_app
import elk_client as client

APP_PROJECT = elk_app.APP_PROJECT
ELK_PROJECT = os.environ.get("ELK_PROJECT", "microcrm-elk")
LOAD = int(os.environ.get("ELK_LOAD", "2000"))
REPORT = Path(__file__).resolve().parents[2] / "artifacts" / "elk" / "report.json"
LOGS = "logs-microcrm.*"
TEST_LABELS = elk_app.TEST_LABELS
# Seuls les événements de l'environnement essayé comptent : d'anciens événements d'un autre projet Compose ne doivent
# pas faire réussir un essai.
THIS_APP = {"term": {"labels.compose_project": APP_PROJECT}}


class CheckFailed(Exception):
    pass


def require(condition, message):
    if not condition:
        raise CheckFailed(message)


def run(*command, check=True):
    result = subprocess.run(command, capture_output=True, text=True, timeout=300)
    if check and result.returncode != 0:
        raise CheckFailed(f"{' '.join(command[:6])} : {result.stderr[-400:]}")
    return result


def elk_containers():
    out = run("docker", "ps", "-a", "--filter", f"label=com.docker.compose.project={ELK_PROJECT}",
              "--format", "{{json .}}").stdout
    return [json.loads(line) for line in out.splitlines()]


def container(project, service):
    out = run("docker", "ps", "-aq", "--filter", f"label=com.docker.compose.project={project}",
              "--filter", f"label=com.docker.compose.service={service}").stdout.split()
    require(out, f"conteneur {project}/{service} introuvable")
    return out[0]


class Stack:
    def __init__(self, front):
        self.front = front.rstrip("/")
        self.env = client.secrets()
        authority = elk_app.authority(self.front)
        # HTTPS : le certificat du front est vérifié avec sa seule autorité, lue dans le conteneur.
        self.tls = {"context": ssl.create_default_context(cadata=authority)} if authority else {}

    def es(self, path, body=None, method=None, user="elastic", variable="ELASTIC_PASSWORD"):
        return client.request(client.elasticsearch_url() + path, user, self.env[variable],
                              method or ("POST" if body is not None else "GET"), body)

    def count(self, query, index=LOGS):
        self.es(f"/{index}/_refresh", method="POST")
        status, body = self.es(f"/{index}/_count", {"query": query})
        require(status == 200, f"comptage : code {status} : {body}")
        return body["count"]

    def hits(self, query, size=10, index=LOGS):
        self.es(f"/{index}/_refresh", method="POST")
        status, body = self.es(f"/{index}/_search", {"query": query, "size": size,
                                                     "sort": [{"@timestamp": "desc"}]})
        require(status == 200, f"recherche : code {status} : {body}")
        return [hit["_source"] for hit in body["hits"]["hits"]]

    def wait(self, probe, what, timeout=120):
        """Répète `probe` jusqu'à une valeur vraie ; retourne (valeur, secondes écoulées)."""
        start = time.monotonic()
        while True:
            value = probe()
            if value:
                return value, time.monotonic() - start
            require(time.monotonic() - start < timeout, f"délai dépassé ({timeout} s) : {what}")
            time.sleep(1)

    def send(self, path, headers=None, data=None):
        """Requête à l'application ; retourne (code, durée en ms). Un code d'erreur est un résultat attendu."""
        call = urllib.request.Request(self.front + path, data=data, headers=headers or {})
        start = time.monotonic()
        try:
            with urllib.request.urlopen(call, timeout=30, **self.tls) as response:
                response.read()
                status = response.status
        except urllib.error.HTTPError as error:
            # Le corps est lu aussi : fermer avant la fin interromprait la réponse, et Caddy n'aurait pas sa durée.
            error.read()
            status = error.code
        return status, (time.monotonic() - start) * 1000


def prefix(path):
    return {"prefix": {"url.path": path}}


def check_services(stack):
    states = {c["Names"]: c["Status"] for c in elk_containers()}
    require(len(states) == 4, f"4 conteneurs attendus : {states}")
    require(all("(healthy)" in status for status in states.values()), f"services pas tous sains : {states}")
    return "4 services sains"


def answers_in_clear(host, port):
    """Envoie une requête HTTP non chiffrée ; vrai si le service y répond en HTTP."""
    try:
        with socket.create_connection((host, port), timeout=10) as connection:
            connection.sendall(b"GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            return connection.recv(16).startswith(b"HTTP/")
    except OSError:
        return False


def check_tls(stack):
    for name, url in (("Elasticsearch", client.elasticsearch_url()), ("Kibana", client.kibana_url() + "/api/status")):
        address = urllib.parse.urlsplit(url)
        require(not answers_in_clear(address.hostname, address.port), f"{name} répond en HTTP non chiffré")
        try:
            # Sans contexte précisé, le certificat est vérifié avec les autorités du système.
            urllib.request.urlopen(url, timeout=10)
            raise CheckFailed(f"{name} : certificat accepté sans l'autorité de l'installation")
        except urllib.error.URLError as error:
            require("CERTIFICATE_VERIFY_FAILED" in str(error.reason), f"{name} : erreur inattendue : {error.reason}")
        status, _ = client.request(url)
        require(status in (200, 401), f"{name} : HTTPS avec l'autorité : code {status}")
    return "HTTP refusé ; certificat accepté avec la seule autorité locale (Elasticsearch, Kibana)"


def check_logstash_mutual_tls(stack):
    result = run("docker", "exec", container(ELK_PROJECT, "elasticsearch"), "curl", "-sv", "--max-time", "10",
                 "--cacert", "config/certs/ca.crt", "https://logstash:5044/", check=False)
    require(result.returncode != 0, "Logstash accepte un client sans certificat")
    reason = [line for line in result.stderr.splitlines() if "alert" in line.lower()]
    require(reason, f"refus sans alerte TLS, autre cause possible : {result.stderr[-400:]}")
    return f"client sans certificat refusé : {reason[0].strip('* ')[:120]}"


def check_ports(stack):
    published = [part.strip() for c in elk_containers() for part in c["Ports"].split(",") if "->" in part]
    require(published, "aucun port publié")
    require(all(part.startswith("127.0.0.1:") for part in published), f"port publié hors du poste : {published}")
    return "ports publiés sur 127.0.0.1 seulement : " + ", ".join(sorted(published))


def check_access_rights(stack):
    status, _ = client.request(client.elasticsearch_url() + f"/{LOGS}/_search")
    require(status == 401, f"accès anonyme : code {status}")
    document = {"@timestamp": "2026-01-01T00:00:00Z", "message": "essai"}
    stream = "logs-microcrm.front-default"
    matrix = [
        # compte, mot de passe, méthode, chemin, corps, code attendu
        ("microcrm_viewer", "VIEWER_PASSWORD", "GET", f"/{LOGS}/_search", None, 200),
        ("microcrm_viewer", "VIEWER_PASSWORD", "POST", f"/{stream}/_doc", document, 403),
        ("microcrm_viewer", "VIEWER_PASSWORD", "DELETE", f"/_data_stream/{stream}", None, 403),
        ("microcrm_direction", "DIRECTION_PASSWORD", "GET", "/dora-microcrm/_search", None, 200),
        # Flux nommé : avec un motif « * », Elasticsearch répond 200 et une liste vide à un compte sans droit.
        ("microcrm_direction", "DIRECTION_PASSWORD", "GET", f"/{stream}/_search", None, 403),
        ("microcrm_logstash", "LOGSTASH_PASSWORD", "GET", f"/{stream}/_search", None, 403),
        ("microcrm_logstash", "LOGSTASH_PASSWORD", "DELETE", f"/_data_stream/{stream}", None, 403),
        ("microcrm_dora", "DORA_PASSWORD", "POST", f"/{stream}/_doc", document, 403),
        ("microcrm_dora", "DORA_PASSWORD", "GET", f"/{LOGS}/_search", None, 403),
    ]
    wrong = []
    for user, variable, method, path, body, expected in matrix:
        status, _ = stack.es(path, body, method, user, variable)
        if status != expected:
            wrong.append(f"{user} {method} {path} : {status} au lieu de {expected}")
    require(not wrong, " ; ".join(wrong))
    return f"anonyme refusé (401) ; {len(matrix)} cas de droits conformes"


def check_witness(stack):
    marker = f"temoin{uuid.uuid4().hex[:12]}"
    path = f"/api/persons/{marker}"
    stack.send(path)
    docs, delay = stack.wait(lambda: stack.hits(prefix(path)), "événement témoin")
    doc = docs[0]
    # Un événement mal daté existe, mais n'apparaît dans aucune recherche sur une période récente.
    age = time.time() - datetime.fromisoformat(doc["@timestamp"].replace("Z", "+00:00")).timestamp()
    require(abs(age) < 300, f"événement du front mal daté : {doc['@timestamp']}")
    require(doc["labels"]["compose_project"] == APP_PROJECT, f"autre environnement : {doc['labels']}")
    require(doc["event"]["dataset"] == "microcrm.front.access", f"jeu de données : {doc['event']}")
    require(doc["http"]["request"]["method"] == "GET" and doc["http"]["response"]["status_code"] >= 400,
            f"méthode ou code : {doc['http']}")
    require(doc["microcrm"]["duration_ms"] > 0 and doc["event"]["duration"] > 0, "durée absente")
    in_range = stack.count({"bool": {"filter": [prefix(path), {"terms": {"source.ip": ["0.0.0.0/0", "::/0"]}}]}})
    require(in_range >= 1, f"source.ip non interrogeable par plage : {doc.get('source')}")
    stack.metrics["delai_temoin_s"] = round(delay, 1)
    stack.metrics["adresse_vue_par_caddy"] = doc["source"]["ip"]
    return f"visible en {delay:.1f} s ; source.ip={doc['source']['ip']} (recherche par plage possible)"


def check_back_events(stack):
    # Une valeur impossible à convertir fait écrire un avertissement au back.
    stack.send(f"/api/persons/avertissement{uuid.uuid4().hex[:8]}")
    docs, _ = stack.wait(lambda: stack.hits({"bool": {"filter": [
        THIS_APP, {"term": {"event.dataset": "microcrm.back"}}, {"term": {"log.level": "warn"}},
        {"range": {"@timestamp": {"gte": "now-15m"}}}]}}), "avertissement du back")
    require(docs[0]["service"]["name"] == "microcrm-back", f"service : {docs[0]['service']}")
    require(docs[0].get("message") and docs[0]["log"].get("logger"), "message ou logger absent")
    return f"événements du back en ECS : niveau, logger et message présents ({docs[0]['log']['logger']})"


def check_no_email(stack):
    canary = f"canari{uuid.uuid4().hex[:12]}"
    marker = f"suite{uuid.uuid4().hex[:12]}"
    stack.send(f"/api/persons/search/findByEmail?email={canary}-parametre@example.net")
    stack.send(f"/api/persons/{canary}-chemin@example.net")
    stack.send(f"/api/persons/{canary}-encode%40example.net")
    stack.send("/api/persons", {"Content-Type": f"{canary}-type@example.net"}, b"x")
    stack.send(f"/api/persons/{marker}")
    stack.wait(lambda: stack.hits(prefix(f"/api/persons/{marker}")), "fin des envois")
    time.sleep(5)
    docs = stack.hits({"bool": {"filter": [THIS_APP, {"range": {"@timestamp": {"gte": "now-10m"}}}]}}, size=5000)
    datasets = {doc["event"]["dataset"] for doc in docs}
    require({"microcrm.front.access", "microcrm.back"} <= datasets,
            f"le front et le back doivent être parmi les événements examinés : {sorted(datasets)}")
    require(any(doc.get("url", {}).get("path") == f"/api/persons/{marker}" for doc in docs),
            "la dernière requête envoyée n'est pas parmi les événements examinés")
    text = json.dumps(docs, ensure_ascii=False)
    require(canary not in text, "adresse électronique témoin trouvée dans Elasticsearch")
    require("masque" in text, "aucune trace des requêtes témoins : l'absence ne prouve rien")
    return f"4 adresses témoins envoyées, aucune dans les {len(docs)} derniers événements ; masquage visible"


def check_client_address(stack):
    """Un client branché sur le réseau de l'application : son adresse doit arriver intacte dans Elasticsearch."""
    marker = f"/api/persons/client{uuid.uuid4().hex[:12]}"
    # Le client affiche sa propre adresse, puis appelle le front (la réponse peut être une erreur).
    command = elk_app.client_command(stack.front, elk_app.OWN_ADDRESS + '; req "$B$1" || true', marker)
    address = run(*command).stdout.split()[0]
    docs, _ = stack.wait(lambda: stack.hits(prefix(marker)), "requête du client")
    require(docs[0]["source"]["ip"] == address, f"source.ip={docs[0]['source']['ip']} au lieu de {address}")
    return f"adresse du client ({address}) retrouvée à l'identique dans source.ip"


def check_unknown_duration(stack):
    """Réponse interrompue : Caddy écrit une durée de 0. Elle est inconnue, et ne doit pas compter comme mesure."""
    path = f"/api/persons/interrompue{uuid.uuid4().hex[:12]}"
    line = json.dumps({"level": "error", "ts": time.time(), "logger": "http.log.access", "msg": "handled request",
                       "request": {"client_ip": "192.0.2.10", "method": "GET", "uri": path},
                       "duration": 0, "size": 65, "status": 500})
    image = run("docker", "inspect", "-f", "{{.Config.Image}}", container(APP_PROJECT, "front")).stdout.strip()
    name = f"elk-essai-{uuid.uuid4().hex[:12]}"
    try:
        # La ligne passe par l'environnement du conteneur : aucun caractère n'est réinterprété par le shell.
        run("docker", "run", "--name", name, "--log-driver", "json-file", *TEST_LABELS,
            "--label", "microcrm_logs=front", "--log-opt", "labels=microcrm_logs", "--env", f"LINE={line}",
            "--entrypoint", "sh", image, "-c", 'printf "%s\\n" "$LINE"')
        docs, _ = stack.wait(lambda: stack.hits(prefix(path)), "ligne d'une réponse interrompue")
    finally:
        run("docker", "rm", "-f", name, check=False)
    doc = docs[0]
    require("duration_ms" not in doc.get("microcrm", {}) and "duration" not in doc["event"],
            f"durée nulle enregistrée comme une mesure : {doc.get('microcrm')} {doc['event']}")
    require("microcrm_duree_inconnue" in doc.get("tags", []), f"événement sans le repère : {doc.get('tags')}")
    return "durée 0 d'une réponse interrompue : aucune durée enregistrée, événement repéré (microcrm_duree_inconnue)"


def check_only_microcrm(stack):
    wanted, foreign = f"voulu{uuid.uuid4().hex[:12]}", f"etranger{uuid.uuid4().hex[:12]}"
    image = run("docker", "inspect", "-f", "{{.Config.Image}}", container(APP_PROJECT, "front")).stdout.strip()
    common = ["docker", "run", "--log-driver", "json-file", *TEST_LABELS, "--entrypoint", "sh"]
    names = [f"elk-essai-{foreign}", f"elk-essai-{wanted}"]
    try:
        run(*common, "--name", names[0], image, "-c", f"echo {foreign}")
        run(*common, "--name", names[1], "--label", "microcrm_logs=front", "--log-opt", "labels=microcrm_logs",
            image, "-c", f"echo {wanted}")
        stack.wait(lambda: stack.count({"match": {"message": wanted}}), "conteneur étiqueté")
        time.sleep(15)
        require(stack.count({"match": {"message": foreign}}) == 0, "journal d'un autre conteneur collecté")
    finally:
        run("docker", "rm", "-f", *names, check=False)
    return "conteneur sans étiquette ignoré ; le même, étiqueté, est collecté"


def check_long_line(stack):
    marker = f"long{uuid.uuid4().hex[:12]}"
    path = f"/api/persons/{marker}" + "a" * 20000
    stack.send(path)

    def find():
        recent = stack.hits({"bool": {"filter": [{"range": {"@timestamp": {"gte": "now-3m"}}}]}}, size=500)
        return [d for d in recent if marker in json.dumps(d)]

    docs, _ = stack.wait(find, "ligne longue")
    got = len(docs[0].get("url", {}).get("path", ""))
    require(got == len(path), f"ligne de plus de 16 Ko mal reconstituée : chemin de {got} caractères "
                              f"au lieu de {len(path)}, jeu {docs[0].get('event')}, {len(docs)} événement(s)")
    return f"ligne de plus de 16 Ko (découpée par Docker) reçue entière : chemin de {got} caractères"


def check_storage_rules(stack):
    status, body = stack.es(f"/{LOGS}/_ilm/explain")
    require(status == 200, f"ILM : code {status}")
    policies = {index: info.get("policy") for index, info in body["indices"].items()}
    require(policies and set(policies.values()) == {"microcrm-logs"}, f"conservation non appliquée : {policies}")
    _, policy = stack.es("/_ilm/policy/microcrm-logs")
    delete_after = policy["microcrm-logs"]["policy"]["phases"]["delete"]["min_age"]
    _, mapping = stack.es(f"/{LOGS}/_mapping/field/source.ip")
    types = {m["mappings"]["source.ip"]["mapping"]["ip"]["type"] for m in mapping.values()}
    require(types == {"ip"}, f"type de source.ip : {types}")
    return f"{len(policies)} index suivis par ILM (suppression {delete_after} après clôture) ; source.ip de type ip"


def check_rotation(stack):
    for service in ("front", "back"):
        config = json.loads(run("docker", "inspect", "-f", "{{json .HostConfig.LogConfig}}",
                                container(APP_PROJECT, service)).stdout)
        require(config["Type"] == "json-file" and config["Config"].get("max-size") == "10m"
                and config["Config"].get("max-file") == "5", f"rotation de {service} : {config}")
    return "front et back : json-file, 5 fichiers de 10 Mo"


def check_logstash_outage(stack):
    marker = f"/api/persons/panne{uuid.uuid4().hex[:12]}"
    logstash = container(ELK_PROJECT, "logstash")
    total = 200
    run("docker", "stop", logstash)
    try:
        for number in range(total):
            stack.send(f"{marker}-{number}")
        require(stack.count(prefix(marker)) == 0, "des événements arrivent alors que Logstash est arrêté")
    finally:
        run("docker", "start", logstash)
    query = {"bool": {"filter": [prefix(marker), {"term": {"event.dataset": "microcrm.front.access"}}]}}
    _, delay = stack.wait(lambda: stack.count(query) >= total, "rattrapage après la panne", timeout=240)
    time.sleep(5)
    received = stack.count(query)
    require(received == total, f"{received} événements pour {total} requêtes")
    stack.metrics["rattrapage_apres_panne_s"] = round(delay, 1)
    return f"Logstash arrêté : {total}/{total} événements retrouvés après relance, en {delay:.0f} s, sans doublon"


def percentile(values, share):
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, round(share * (len(ordered) - 1)))]


def check_load(stack):
    marker = f"/api/persons/charge{uuid.uuid4().hex[:12]}"
    start = time.monotonic()
    with ThreadPoolExecutor(max_workers=20) as pool:
        results = list(pool.map(lambda n: stack.send(f"{marker}-{n}"), range(LOAD)))
    sent = time.monotonic() - start
    query = {"bool": {"filter": [prefix(marker), {"term": {"event.dataset": "microcrm.front.access"}}]}}
    _, lag = stack.wait(lambda: stack.count(query) >= LOAD, "fin de l'ingestion", timeout=300)
    received = stack.count(query)
    require(received == LOAD, f"{received} événements pour {LOAD} requêtes")
    _, body = stack.es(f"/{LOGS}/_search", {"size": 0, "query": query, "aggs": {
        "durations": {"percentiles": {"field": "microcrm.duration_ms", "percents": [50, 95, 99]}}}})
    server = {key: round(value, 2) for key, value in body["aggregations"]["durations"]["values"].items()}
    durations = [duration for _, duration in results]
    stack.metrics["charge"] = {
        "requetes": LOAD, "simultanees": 20, "duree_envoi_s": round(sent, 1), "debit_req_s": round(LOAD / sent),
        "attente_ingestion_s": round(lag, 1), "evenements_recus": received,
        "client_ms": {"p50": round(statistics.median(durations), 2), "p95": round(percentile(durations, 0.95), 2)},
        "serveur_ms_selon_elk": {"p50": server["50.0"], "p95": server["95.0"], "p99": server["99.0"]},
    }
    return (f"{received}/{LOAD} événements, {LOAD / sent:.0f} req/s, ingestion terminée {lag:.1f} s après l'envoi ; "
            f"p95 vu par ELK : {server['95.0']} ms")


def check_setup_again(stack):
    for part in ("elasticsearch", "kibana"):
        run(sys.executable, str(Path(__file__).with_name("elk_setup.py")), part)
    return "mise en place relancée sans erreur"


CHECKS = (
    ("T01", "Services démarrés et sains", check_services),
    ("T02", "TLS obligatoire et certificat vérifié", check_tls),
    ("T03", "Logstash exige un certificat client", check_logstash_mutual_tls),
    ("T04", "Aucun port ouvert sur le réseau", check_ports),
    ("T05", "Droits par compte", check_access_rights),
    ("T06", "Événement témoin du front jusqu'à Elasticsearch", check_witness),
    ("T07", "Événements du back", check_back_events),
    ("T08", "Aucune adresse électronique dans Elasticsearch", check_no_email),
    ("T09", "Seul MicroCRM est collecté", check_only_microcrm),
    ("T10", "Ligne de journal de plus de 16 Ko", check_long_line),
    ("T11", "Conservation et types des champs", check_storage_rules),
    ("T12", "Rotation des journaux de l'application", check_rotation),
    ("T13", "Panne de Logstash sans perte", check_logstash_outage),
    ("T14", "Charge sans perte et temps de réponse", check_load),
    ("T15", "Mise en place relançable", check_setup_again),
    ("T16", "Adresse réelle d'un client conservée jusqu'à Elasticsearch", check_client_address),
    ("T17", "Durée inconnue jamais comptée comme zéro", check_unknown_duration),
)


def resources(stack):
    out = run("docker", "stats", "--no-stream", "--format", "{{.Name}}\t{{.MemUsage}}",
              *[c["Names"] for c in elk_containers()]).stdout
    stack.metrics["memoire"] = dict(line.split("\t") for line in out.splitlines())
    status, body = stack.es(f"/_cat/indices/.ds-logs-microcrm*?format=json&bytes=b&expand_wildcards=all")
    if status == 200:
        stack.metrics["stockage_journaux"] = {
            "documents": sum(int(index["docs.count"] or 0) for index in body),
            "octets": sum(int(index["store.size"] or 0) for index in body)}


def markdown(results, metrics):
    lines = ["| Test | Objet | Résultat | Constat |", "|---|---|---|---|"]
    lines += [f"| {r['id']} | {r['title']} | {'réussi' if r['ok'] else '**échec**'} | "
              f"{r['detail'].replace('|', '/')} |" for r in results]
    passed = sum(r["ok"] for r in results)
    return "\n".join([f"**{passed}/{len(results)} tests réussis.**", "", *lines, "", "Mesures :", "", "```json",
                      json.dumps(metrics, indent=2, ensure_ascii=False), "```"])


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: elk_check.py <URL du front>")
    stack = Stack(sys.argv[1])
    stack.metrics = {}
    only = os.environ.get("ELK_ONLY", "").split()
    results = []
    for identifier, title, check in CHECKS:
        if only and identifier not in only:
            continue
        try:
            results.append({"id": identifier, "title": title, "ok": True, "detail": check(stack)})
        except Exception as error:  # un test en échec ne doit pas empêcher les suivants
            results.append({"id": identifier, "title": title, "ok": False,
                            "detail": f"{type(error).__name__}: {error}"[:600]})
        print(f"{identifier} {'OK  ' if results[-1]['ok'] else 'ÉCHEC'} {results[-1]['detail']}",
              file=sys.stderr, flush=True)
    try:
        resources(stack)
    except CheckFailed as error:
        print(f"mesures de ressources impossibles : {error}", file=sys.stderr)
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text(json.dumps({"date": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "tests": results,
                                  "mesures": stack.metrics}, indent=2, ensure_ascii=False))
    print(markdown(results, stack.metrics))
    sys.exit(0 if all(r["ok"] for r in results) else 1)


if __name__ == "__main__":
    main()
