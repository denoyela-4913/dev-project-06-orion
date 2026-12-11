#!/usr/bin/env python3
"""But: éprouver le filtre Logstash (deploy/elk/logstash/pipeline/logs.conf) sans pile ELK : les mêmes lignes de journal,
reçues de Docker (poste, EC2) ou de Kubernetes (EKS), doivent donner les mêmes champs.
Fonctionnement: lance Logstash (image de deploy/elk/compose.yaml) avec le filtre du dépôt entre l'entrée et la sortie
standard, et compare les événements produits.
Usage: python3 scripts/elk/elk_pipeline_check.py        (Docker requis, environ une minute)
Code de sortie 1 si un contrôle échoue.
"""

import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ELK = Path(__file__).resolve().parents[2] / "deploy" / "elk"
TIME = "2026-12-11T10:00:00.000Z"

LINES = {
    "front": json.dumps({"level": "info", "ts": 1796983200.5, "logger": "http.log.access.log0", "msg": "handled request",
                         "request": {"client_ip": "192.0.2.7", "remote_ip": "192.0.2.8", "method": "GET",
                                     "uri": "/api/persons?email=jean%40example.net", "host": "localhost"},
                         "status": 200, "duration": 0.012, "size": 345}),
    "back": json.dumps({"@timestamp": "2026-12-11T10:00:01.000Z", "log": {"level": "WARN", "logger": "Exemple"},
                        "message": "adresse refusée pour jean@example.net", "service": {"version": "1.2.3"},
                        "ecs": {"version": "8.11"}}),
    "text": "ligne libre de jean@example.net",
}


def from_docker(case, part, line):
    return {"@timestamp": TIME, "message": line, "test": case,
            "docker": {"log": line + "\n", "stream": "stdout", "time": TIME,
                       "attrs": {"microcrm_logs": part, "com.docker.compose.project": "microcrm-production"}}}


def from_kubernetes(case, part, line):
    # Ce que Filebeat envoie (deploy/elk/kubernetes/filebeat.yaml) : heure et flux lus dans le journal du nœud.
    return {"@timestamp": TIME, "message": line, "test": case, "stream": "stdout", "microcrm_logs": part,
            "log": {"file": {"path": "/var/log/containers/exemple.log"}, "offset": 12}}


def run_filter(events):
    pipeline = (ELK / "logstash" / "pipeline" / "logs.conf").read_text()
    filtering = pipeline[pipeline.index("\nfilter {"):pipeline.index("\noutput {")]
    # Le champ « test » désigne le cas : le filtre efface tout le reste, il est donc mis de côté puis remis.
    config = ('input { stdin { codec => json_lines } }\n'
              'filter { mutate { rename => { "test" => "[@metadata][test]" } } }\n' + filtering +
              '\nfilter { mutate { add_field => { "test" => "%{[@metadata][test]}" } } }\n'
              'output { stdout { codec => json_lines } }\n')
    image = re.search(r"image: (docker\.elastic\.co/logstash/logstash\S+)", (ELK / "compose.yaml").read_text()).group(1)
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "logs.conf"
        path.write_text(config)
        path.chmod(0o644)
        Path(folder).chmod(0o755)
        result = subprocess.run(
            ["docker", "run", "--rm", "-i", "-e", "LS_JAVA_OPTS=-Xms384m -Xmx384m", "-v", f"{folder}:/essai:ro", image,
             "logstash", "-f", "/essai/logs.conf", "--pipeline.ecs_compatibility", "v8", "--log.level", "error"],
            input="".join(json.dumps(event) + "\n" for event in events), capture_output=True, text=True, timeout=400,
            check=False)
    produced = [json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]
    if len(produced) != len(events):
        sys.exit(f"ÉCHEC: {len(produced)} événements produits pour {len(events)}\n{result.stdout[-2000:]}\n{result.stderr[-2000:]}")
    return {event.pop("test"): event for event in produced}


def main():
    cases = [(part, "front" if part == "text" else part, line) for part, line in LINES.items()]
    out = run_filter([from_docker(f"docker-{case}", part, line) for case, part, line in cases] +
                     [from_kubernetes(f"kube-{case}", part, line) for case, part, line in cases])
    failures = []
    for case, part, _ in cases:
        docker, kube = out[f"docker-{case}"], out[f"kube-{case}"]
        for event in (docker, kube):
            event.pop("@version", None)
        docker["labels"].pop("compose_project")  # sans objet hors de Compose
        if docker != kube:
            failures.append(f"{case} :\n  Docker     {json.dumps(docker, sort_keys=True)}\n  Kubernetes "
                            f"{json.dumps(kube, sort_keys=True)}")
        if kube.get("service", {}).get("name") != f"microcrm-{part}" or "example.net" in json.dumps(kube):
            failures.append(f"{case} : mauvaise partie ou adresse électronique non masquée : {json.dumps(kube)}")
    if failures:
        print("ÉCHEC:\n" + "\n".join(failures))
        return 1
    print(f"OK: {len(cases)} lignes, mêmes champs depuis Docker et depuis Kubernetes, adresses masquées")
    return 0


if __name__ == "__main__":
    sys.exit(main())
