#!/usr/bin/env python3
"""But: mesurer ce que coûte ELK sous un débit soutenu, pour le dimensionner : événements perdus, retard
d'ingestion, mémoire, processeur, mémoire Java d'Elasticsearch, rejets, redémarrages et place sur le disque.

Fonctionnement: envoie à l'application, depuis le poste, des requêtes de lecture variées à débit constant, palier par
palier (une requête donne un événement d'accès du front ; certaines font aussi écrire le back). Toutes les 30 s,
compare les événements indexés aux requêtes terminées et relève les ressources. **Trafic d'essai.** Aucune écriture
dans la base : les écritures tentées viennent d'une origine étrangère et sont refusées.

Usage: elk_sizing.py <URL du front>        (application et pile ELK démarrées, sans autre trafic)
Paramètres: SIZING_STEPS, paliers « débit:secondes » séparés par des espaces (défaut « 10:1200 100:600 ») ;
APP_PROJECT, ELK_PROJECT comme pour elk_check.py.
Sortie: un résumé Markdown, et toutes les mesures dans artifacts/elk/sizing.json. Code 1 si un critère n'est pas tenu :
aucun événement perdu, retard maximal sous 60 s, aucun redémarrage ni arrêt par manque de mémoire.
"""

import json
import os
import secrets
import sys
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

import elk_check
import elk_client as client

REPORT = Path(__file__).resolve().parent.parent / "artifacts" / "elk" / "sizing.json"
SERVICES = ("elasticsearch", "logstash", "kibana", "filebeat")
MAX_LAG_SECONDS = 60
SAMPLE_SECONDS = 30


# --- Calculs, éprouvés par scripts/tests/test_elk_sizing.py ---

def parse_steps(text):
    steps = []
    for part in text.split():
        rate, seconds = part.split(":")
        steps.append((int(rate), int(seconds)))
    if not steps or any(rate <= 0 or seconds <= 0 for rate, seconds in steps):
        raise ValueError(f"paliers invalides : {text!r}")
    return steps


def disk_estimate_gb(events_per_second, bytes_per_event, kept_days, usable_share, fixed_gb):
    """Disque à prévoir : données gardées, divisées par la part du disque utilisable, plus les besoins fixes."""
    data = events_per_second * 86400 * kept_days * bytes_per_event
    return round(data / usable_share / 1e9 + fixed_gb, 1)


def verdict(sent, indexed, max_lag_seconds, restarts, out_of_memory):
    problems = []
    if indexed < sent:
        problems.append(f"{sent - indexed} événements manquants")
    if max_lag_seconds > MAX_LAG_SECONDS:
        problems.append(f"retard de {max_lag_seconds:.0f} s")
    if restarts or out_of_memory:
        problems.append(f"{restarts} redémarrage(s), {out_of_memory} arrêt(s) par manque de mémoire")
    return problems


def disk_watermarks(settings):
    """Seuils de disque de la répartition des index : low, high et flood_stage, avec leur marge maximale.

    D'autres réglages contiennent « disk.watermark » (fusion des segments, par exemple) : seul le préfixe exact compte.
    """
    prefix = "cluster.routing.allocation.disk.watermark."
    return {key[len(prefix):]: value for key, value in settings.items()
            if key.startswith(prefix) and "frozen" not in key}


# --- Mesures ---

def random_request(draw=None):
    """Chemin et en-têtes variés : un trafic trop répétitif se compresserait anormalement bien.

    `draw` (0 à 99) choisit le type de requête ; il est tiré au sort s'il n'est pas donné.
    """
    token = uuid.uuid4().hex
    draw = secrets.randbelow(100) if draw is None else draw
    if draw < 30:
        return f"/?v={token}", {}, None
    if draw < 55:
        return "/api/organizations", {}, None
    if draw < 70:
        return "/api/persons", {}, None
    if draw < 85:
        return f"/api/persons/{10_000 + secrets.randbelow(9_990_000)}", {}, None
    if draw < 98:
        return f"/assets/{token[: 8 + secrets.randbelow(25)]}.js", {}, None
    return "/api/persons", {"Content-Type": "application/json", "Origin": "http://ailleurs.example"}, b"{}"


class Sizing:
    def __init__(self, front):
        self.stack = elk_check.Stack(front)
        self.completed = 0
        self.errors = 0
        self.lock = threading.Lock()
        self.samples = []
        self.start = datetime.now(timezone.utc)

    def one_request(self):
        path, headers, data = random_request()
        try:
            self.stack.send(path, headers, data)
        except OSError:
            with self.lock:
                self.errors += 1
            return
        with self.lock:
            self.completed += 1

    def events(self):
        return {"bool": {"filter": [elk_check.THIS_APP, {"term": {"event.dataset": "microcrm.front.access"}},
                                    {"range": {"@timestamp": {"gte": self.start.isoformat()}}}]}}

    def lag(self):
        """(événements pas encore indexés, âge en secondes du plus récent indexé)."""
        completed = self.completed
        indexed = self.stack.count(self.events())
        latest = self.stack.hits(self.events(), size=1)
        age = 0.0
        if latest:
            stamp = datetime.fromisoformat(latest[0]["@timestamp"].replace("Z", "+00:00"))
            age = (datetime.now(timezone.utc) - stamp).total_seconds()
        return max(0, completed - indexed), indexed, age

    def elk(self, path):
        status, body = self.stack.es(path)
        elk_check.require(status == 200, f"{path} : code {status}")
        return body

    def resources(self, containers):
        out = elk_check.run("docker", "stats", "--no-stream", "--format", "{{.Name}}\t{{.CPUPerc}}\t{{.MemPerc}}\t"
                            "{{.MemUsage}}", *containers.values()).stdout
        by_name = {line.split("\t")[0]: line.split("\t")[1:] for line in out.splitlines()}
        found = {}
        for service, identifier in containers.items():
            name = elk_check.run("docker", "inspect", "-f", "{{.Name}}", identifier).stdout.strip().lstrip("/")
            cpu, share, usage = by_name[name]
            found[service] = {"cpu_pct": float(cpu.rstrip("%")), "mem_pct": float(share.rstrip("%")), "mem": usage}
        nodes = self.elk("/_nodes/stats/jvm,thread_pool")["nodes"]
        node = next(iter(nodes.values()))
        return found, node["jvm"]["mem"]["heap_used_percent"], node["thread_pool"]["write"]["rejected"]

    def storage(self, containers):
        indices = self.elk("/_cat/indices/.ds-logs-microcrm*?format=json&bytes=b&expand_wildcards=all")

        def size(service, directory):
            out = elk_check.run("docker", "exec", containers[service], "du", "-sb", directory, check=False).stdout
            return int(out.split()[0]) if out.split() else None

        return {"documents": sum(int(i["docs.count"] or 0) for i in indices),
                "index_octets": sum(int(i["store.size"] or 0) for i in indices),
                "dossier_elasticsearch_octets": size("elasticsearch", "/usr/share/elasticsearch/data"),
                "file_logstash_octets": size("logstash", "/usr/share/logstash/data/queue")}

    def settle(self):
        """Écrit les segments sur le disque avant de mesurer leur taille."""
        self.stack.es("/logs-microcrm.*/_flush", method="POST")
        self.stack.es("/logs-microcrm.*/_refresh", method="POST")

    def run_step(self, pool, containers, rate, seconds):
        begin, done_before = time.monotonic(), self.completed
        next_sample = begin + SAMPLE_SECONDS
        for number in range(rate * seconds):
            delay = begin + number / rate - time.monotonic()
            if delay > 0:
                time.sleep(delay)
            pool.submit(self.one_request)
            if time.monotonic() >= next_sample:
                pending, indexed, age = self.lag()
                resources, heap, rejected = self.resources(containers)
                sample = {"palier_req_s": rate, "t_s": round(time.monotonic() - begin), "terminees": self.completed,
                          "indexees": indexed, "en_attente": pending, "age_dernier_s": round(age, 1),
                          "tas_es_pct": heap, "rejets_ecriture": rejected, "services": resources}
                self.samples.append(sample)
                print(f"{rate} req/s, t={sample['t_s']} s : {pending} en attente, dernier événement {age:.0f} s, "
                      f"tas ES {heap} %", file=sys.stderr, flush=True)
                next_sample += SAMPLE_SECONDS
        elapsed = time.monotonic() - begin
        return {"palier_req_s": rate, "duree_s": seconds, "requetes_prevues": rate * seconds,
                "debit_obtenu_req_s": round((self.completed - done_before) / elapsed, 1)}

    def measure(self, steps):
        containers = {service: elk_check.container(elk_check.ELK_PROJECT, service) for service in SERVICES}
        self.settle()
        before = self.storage(containers)
        done = []
        with ThreadPoolExecutor(max_workers=64) as pool:
            for rate, seconds in steps:
                done.append(self.run_step(pool, containers, rate, seconds))
        sent = self.completed
        _, delay = self.stack.wait(lambda: self.stack.count(self.events()) >= sent, "fin de l'ingestion",
                                   timeout=600)
        time.sleep(5)
        indexed = self.stack.count(self.events())
        self.settle()
        time.sleep(10)
        after = self.storage(containers)
        restarts = oom = 0
        for identifier in containers.values():
            state = json.loads(elk_check.run("docker", "inspect", identifier).stdout)[0]
            restarts += state["RestartCount"]
            oom += bool(state["State"]["OOMKilled"])
        max_age = max((s["age_dernier_s"] for s in self.samples), default=0)
        cluster = self.elk("/_cluster/settings?include_defaults=true&flat_settings=true")
        watermarks = disk_watermarks(cluster["defaults"])
        added_documents = after["documents"] - before["documents"]
        added_bytes = after["index_octets"] - before["index_octets"]
        peaks = {service: max((s["services"][service]["mem_pct"] for s in self.samples), default=0)
                 for service in SERVICES}
        cpu = {service: max((s["services"][service]["cpu_pct"] for s in self.samples), default=0)
               for service in SERVICES}
        return {
            "debut": self.start.isoformat(timespec="seconds"), "paliers": done, "requetes_terminees": sent,
            "erreurs_envoi": self.errors, "evenements_front_indexes": indexed,
            "retard_max_dernier_evenement_s": max_age,
            "attente_max_evenements": max((s["en_attente"] for s in self.samples), default=0),
            "rattrapage_final_s": round(delay, 1), "redemarrages": restarts, "arrets_memoire": oom,
            "memoire_max_pct_du_plafond": peaks, "cpu_max_pct": cpu,
            "tas_es_max_pct": max((s["tas_es_pct"] for s in self.samples), default=0),
            "rejets_ecriture": max((s["rejets_ecriture"] for s in self.samples), default=0),
            "disque_avant": before, "disque_apres": after, "documents_ajoutes": added_documents,
            "octets_par_document": round(added_bytes / added_documents) if added_documents > 0 else None,
            "seuils_disque_elasticsearch": watermarks,
            "criteres_non_tenus": verdict(sent, indexed, max_age, restarts, oom),
            "echantillons": self.samples,
        }


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: elk_sizing.py <URL du front>")
    steps = parse_steps(os.environ.get("SIZING_STEPS", "10:1200 100:600"))
    client.secrets()
    result = Sizing(sys.argv[1]).measure(steps)
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text(json.dumps(result, indent=2, ensure_ascii=False))
    summary = {key: value for key, value in result.items() if key != "echantillons"}
    print("```json\n" + json.dumps(summary, indent=2, ensure_ascii=False) + "\n```")
    sys.exit(1 if result["criteres_non_tenus"] or result["erreurs_envoi"] else 0)


if __name__ == "__main__":
    main()
