#!/usr/bin/env python3
"""But: dire dans quel état est la pile ELK de la machine, en un rapport lisible (Markdown) ou exploitable (JSON).

Usage (sur la machine d'ELK, après scripts/elk/elk.sh start ; lancé par les rôles Ansible elk_verifier et elk_rapport) :
  elk_rapport.py [json|markdown]     défaut : json
Le rapport contient une liste de contrôles (`checks`) ; le code de sortie est 0 même si un contrôle échoue : c'est
l'appelant qui décide (le rôle elk_verifier échoue, le rôle elk_rapport garde le rapport tel quel).
Aucun mot de passe n'est affiché ni écrit : ils sont lus dans deploy/elk/.env pour interroger Elasticsearch et Kibana.
Bibliothèque standard seule ; chemins fixes (aucun ne vient de la ligne de commande).
"""

import json
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

import elk_client as client

# Seuils : le noyau exige 262 144 pour Elasticsearch ; au-delà de 85 % le disque se remplit trop vite pour être sûr.
MAX_MAP_COUNT_MINIMUM = 262144
DISK_USED_MAXIMUM_PERCENT = 85
HEAP_USED_MAXIMUM_PERCENT = 90
EXPECTED_SERVICES = {"elasticsearch", "logstash", "kibana", "filebeat"}
PROJECT = "microcrm-elk"


def read_text(path):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return ""


def memory_mib():
    """Mémoire totale et disponible de la machine, en Mio (lue dans /proc/meminfo)."""
    values = {}
    for line in read_text("/proc/meminfo").splitlines():
        name, _, rest = line.partition(":")
        values[name] = int(rest.split()[0]) // 1024 if rest.split() else 0
    return {"total": values.get("MemTotal", 0), "available": values.get("MemAvailable", 0)}


def containers():
    """Services Compose du projet ELK : nom, état et santé, d'après `docker ps`."""
    result = subprocess.run(
        ["docker", "ps", "-a", "--filter", f"label=com.docker.compose.project={PROJECT}",
         "--format", "{{.Label \"com.docker.compose.service\"}}|{{.State}}|{{.Status}}"],
        capture_output=True, text=True, check=False)
    found = []
    for line in result.stdout.splitlines():
        service, state, status = (line.split("|") + ["", ""])[:3]
        health = "healthy" if "(healthy)" in status else "unhealthy" if "(unhealthy)" in status else "none"
        found.append({"service": service, "state": state, "health": health, "status": status})
    return sorted(found, key=lambda item: item["service"])


def elasticsearch(password):
    base = client.elasticsearch_url()
    info = {"reachable": False}
    status, body = client.request(base, "elastic", password, timeout=15)
    if status != 200 or not isinstance(body, dict):
        info["error"] = f"code {status}"
        return info
    info.update(reachable=True, version=body.get("version", {}).get("number"))
    status, health = client.request(f"{base}/_cluster/health", "elastic", password, timeout=15)
    if status == 200 and isinstance(health, dict):
        info["health"] = {key: health.get(key) for key in
                          ("status", "number_of_nodes", "active_shards", "unassigned_shards")}
    status, indices = client.request(f"{base}/_cat/indices?format=json&bytes=b&h=index,health,docs.count,store.size",
                                     "elastic", password, timeout=15)
    if status == 200 and isinstance(indices, list):
        info["indices"] = sorted(
            ({"name": item["index"], "health": item["health"], "docs": int(item.get("docs.count") or 0),
              "bytes": int(item.get("store.size") or 0)} for item in indices if not item["index"].startswith(".")),
            key=lambda item: item["name"])
    status, nodes = client.request(f"{base}/_nodes/stats/jvm", "elastic", password, timeout=15)
    if status == 200 and isinstance(nodes, dict):
        heaps = [node["jvm"]["mem"]["heap_used_percent"] for node in nodes.get("nodes", {}).values()]
        info["heap_used_percent"] = max(heaps) if heaps else None
    return info


def kibana(password):
    base = client.kibana_url()
    info = {"reachable": False}
    status, body = client.request(f"{base}/api/status", "elastic", password, timeout=15)
    if status != 200 or not isinstance(body, dict):
        info["error"] = f"code {status}"
        return info
    info.update(reachable=True, version=body.get("version", {}).get("number"),
                level=body.get("status", {}).get("overall", {}).get("level"))
    status, found = client.request(f"{base}/api/saved_objects/_find?type=dashboard&fields=title&per_page=100",
                                   "elastic", password, timeout=15)
    if status == 200 and isinstance(found, dict):
        info["dashboards"] = sorted(item["attributes"]["title"] for item in found.get("saved_objects", []))
    return info


def check(name, ok, detail):
    return {"name": name, "ok": bool(ok), "detail": detail}


def evaluate(report):
    """Contrôles d'état, déduits du rapport seul (donc testables sans machine)."""
    checks = []
    maximum = report["host"]["max_map_count"]
    checks.append(check("vm.max_map_count", maximum >= MAX_MAP_COUNT_MINIMUM,
                        f"{maximum} (minimum {MAX_MAP_COUNT_MINIMUM})"))
    percent = report["host"]["disk_used_percent"]
    checks.append(check("disque", percent < DISK_USED_MAXIMUM_PERCENT, f"{percent} % utilisés"))
    services = {item["service"]: item for item in report["containers"]}
    missing = sorted(EXPECTED_SERVICES - services.keys())
    checks.append(check("quatre services présents", not missing, "manquants : " + ", ".join(missing) if missing else "ok"))
    bad = sorted(name for name, item in services.items() if item["state"] != "running" or item["health"] == "unhealthy")
    checks.append(check("services démarrés et sains", not bad and not missing, "à examiner : " + ", ".join(bad) if bad else "ok"))
    elastic = report["elasticsearch"]
    checks.append(check("Elasticsearch répond", elastic["reachable"], elastic.get("version") or elastic.get("error", "")))
    cluster = elastic.get("health", {}).get("status")
    checks.append(check("grappe verte ou jaune", cluster in ("green", "yellow"), str(cluster)))
    heap = elastic.get("heap_used_percent")
    checks.append(check("tas Java", heap is not None and heap < HEAP_USED_MAXIMUM_PERCENT, f"{heap} % utilisés"))
    web = report["kibana"]
    checks.append(check("Kibana disponible", web["reachable"] and web.get("level") == "available",
                        str(web.get("level") or web.get("error"))))
    return checks


def collect():
    usage = shutil.disk_usage("/")
    secrets = client.secrets()
    report = {
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "host": {
            "name": read_text("/etc/hostname"),
            "uptime_seconds": int(float((read_text("/proc/uptime") or "0").split()[0])),
            "max_map_count": int(read_text("/proc/sys/vm/max_map_count") or 0),
            "memory_mib": memory_mib(),
            "disk_used_percent": round(100 * usage.used / usage.total),
            "disk_free_gib": round(usage.free / 2**30, 1),
        },
        "containers": containers(),
    }
    report["elasticsearch"] = elasticsearch(secrets.get("ELASTIC_PASSWORD", ""))
    report["kibana"] = kibana(secrets.get("ELASTIC_PASSWORD", ""))
    report["checks"] = evaluate(report)
    report["ok"] = all(item["ok"] for item in report["checks"])
    return report


def markdown(report):
    host, elastic, web = report["host"], report["elasticsearch"], report["kibana"]
    memory = host["memory_mib"]
    lines = [
        f"# Rapport ELK du {report['generated_at']}", "",
        f"**État général : {'bon' if report['ok'] else 'à examiner'}**", "",
        "## Contrôles", "", "| Contrôle | Résultat | Détail |", "|---|---|---|",
    ]
    lines += [f"| {item['name']} | {'ok' if item['ok'] else '**ÉCHEC**'} | {item['detail']} |"
              for item in report["checks"]]
    lines += ["", "## Machine", "",
              f"- hôte {host['name']}, allumé depuis {host['uptime_seconds'] // 60} min",
              f"- mémoire : {memory['available']} Mio disponibles sur {memory['total']} Mio",
              f"- disque : {host['disk_used_percent']} % utilisés, {host['disk_free_gib']} Gio libres", "",
              "## Services", "", "| Service | État | Santé |", "|---|---|---|"]
    lines += [f"| {item['service']} | {item['state']} | {item['health']} |" for item in report["containers"]]
    lines += ["", "## Elasticsearch", "", f"- version {elastic.get('version', 'inconnue')}, "
              f"grappe {elastic.get('health', {}).get('status', 'inconnue')}"]
    if elastic.get("indices"):
        lines += ["", "| Index | Santé | Documents | Octets |", "|---|---|---|---|"]
        lines += [f"| {item['name']} | {item['health']} | {item['docs']} | {item['bytes']} |"
                  for item in elastic["indices"]]
    else:
        lines += ["- aucun index de données pour l'instant"]
    lines += ["", "## Kibana", "", f"- version {web.get('version', 'inconnue')}, état {web.get('level', 'inconnu')}"]
    lines += [f"- tableau de bord : {title}" for title in web.get("dashboards", [])]
    return "\n".join(lines) + "\n"


def main():
    output_format = sys.argv[1] if len(sys.argv) > 1 else "json"
    if output_format not in ("json", "markdown"):
        raise SystemExit("Usage: elk_rapport.py [json|markdown]")
    report = collect()
    print(json.dumps(report, indent=2, ensure_ascii=False) if output_format == "json" else markdown(report), end="")


if __name__ == "__main__":
    main()
