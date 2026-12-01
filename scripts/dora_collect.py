#!/usr/bin/env python3
"""But: calculer les métriques DORA de MicroCRM à partir de l'historique réel de GitHub et du dépôt, et les envoyer
dans Elasticsearch.

Usage: dora_collect.py [--index]     (à la racine du dépôt ; `gh` connecté, historique Git complet avec les tags)
  --index  envoie aussi les mesures dans l'index dora-microcrm (pile démarrée par scripts/elk.sh start)
Sortie: un rapport Markdown sur la sortie standard, et les mêmes données dans artifacts/dora/report.json.

Définitions (docs/DORA.md). Un déploiement est :
- en production : un lancement de promote.yml réussi ou en échec ;
- en staging : une tentative du job `staging` de ci.yml sur main, réussie ou en échec.
Rien n'est estimé : une mesure sans donnée vaut « non mesurable », jamais zéro. Les incidents viennent de
deploy/elk/dora/incidents.json. Chaque envoi remplace les documents de mêmes identifiants (relançable).
"""

import json
import statistics
import subprocess
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INCIDENTS = ROOT / "deploy" / "elk" / "dora" / "incidents.json"
REPORT = ROOT / "artifacts" / "dora" / "report.json"
INDEX = "dora-microcrm"
ENVIRONMENTS = ("production", "staging")
OUTCOMES = ("success", "failure")


def instant(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def hours(start, end):
    return (instant(end) - instant(start)).total_seconds() / 3600


def command(*arguments):
    result = subprocess.run(arguments, capture_output=True, text=True, cwd=ROOT, timeout=120)
    if result.returncode != 0:
        raise SystemExit(f"ÉCHEC: {' '.join(arguments[:4])} : {result.stderr[-500:]}")
    return result.stdout


def github_items(path, key):
    """Tous les éléments d'une liste paginée de l'API. `gh` déduit le dépôt : aucun identifiant n'est écrit ici."""
    out = command("gh", "api", "--paginate", f"repos/{{owner}}/{{repo}}/{path}", "--jq", f".{key}[] | @json")
    return [json.loads(line) for line in out.splitlines()]


# --- Calculs (sans accès extérieur, éprouvés par scripts/test_dora.py) ---

def production_deployments(runs):
    return [{"environment": "production", "at": run["updated_at"], "commit": run["head_sha"],
             "version": run["head_branch"], "outcome": run["conclusion"], "run_id": run["id"], "attempt": run["run_attempt"]}
            for run in runs if run["event"] == "release" and run["conclusion"] in OUTCOMES]


def staging_deployments(run, jobs):
    """Une tentative de déploiement par job `staging` réellement joué, y compris dans les tentatives relancées."""
    return [{"environment": "staging", "at": job["completed_at"], "commit": run["head_sha"], "version": None,
             "outcome": job["conclusion"], "run_id": run["id"], "attempt": job.get("run_attempt", 1)}
            for job in jobs if job["name"] == "staging" and job["conclusion"] in OUTCOMES]


def pipeline_runs(runs):
    return [{"at": run["updated_at"], "commit": run["head_sha"], "outcome": run["conclusion"], "run_id": run["id"],
             "duration_minutes": round(hours(run["run_started_at"], run["updated_at"]) * 60, 2)}
            for run in runs if run["conclusion"] in OUTCOMES]


def changes_of(deployments, commits_between, first_baseline):
    """Délai de chaque changement : de sa date d'auteur à son premier déploiement réussi dans l'environnement.

    `commits_between(base, commit)` donne les (sha, date d'auteur) présents dans `commit` et pas dans `base`.
    `first_baseline(deployment)` donne la base du premier déploiement réussi, ou None s'il n'y en a pas de défendable.
    """
    changes, previous, seen = [], None, set()
    for deployment in sorted((d for d in deployments if d["outcome"] == "success"), key=lambda d: instant(d["at"])):
        base = previous["commit"] if previous else first_baseline(deployment)
        previous = deployment
        if base is None:
            continue
        for sha, authored in commits_between(base, deployment["commit"]):
            if sha not in seen:
                seen.add(sha)
                changes.append({"environment": deployment["environment"], "commit": sha, "at": deployment["at"],
                                "lead_time_hours": round(hours(authored, deployment["at"]), 3),
                                "run_id": deployment["run_id"]})
    return changes


def recoveries(deployments):
    """Du premier déploiement en échec au déploiement réussi suivant. Un échec non suivi d'un succès reste ouvert."""
    done, failed = [], None
    for deployment in sorted(deployments, key=lambda d: instant(d["at"])):
        if deployment["outcome"] == "failure":
            failed = failed or deployment
        elif failed:
            done.append({"environment": deployment["environment"], "at": deployment["at"],
                         "commit": failed["commit"], "run_id": failed["run_id"],
                         "restore_time_hours": round(hours(failed["at"], deployment["at"]), 3)})
            failed = None
    return done


def median(values):
    return round(statistics.median(values), 2) if values else None


def summarize(environment, deployments, changes, restored, incidents):
    here = [d for d in deployments if d["environment"] == environment]
    own = [i for i in incidents if i["environment"] == environment]
    successes = [d for d in here if d["outcome"] == "success"]
    blamed = {i["commit"] for i in own}
    failed = [d for d in here if d["outcome"] == "failure" or d["commit"] in blamed]
    span = None
    if len(here) > 1:
        moments = sorted(instant(d["at"]) for d in here)
        span = round((moments[-1] - moments[0]).total_seconds() / 86400, 2)
    leads = [c["lead_time_hours"] for c in changes if c["environment"] == environment]
    return {
        "deployments": len(here),
        "successful": len(successes),
        "observed_days": span,
        # Sous un jour d'observation, une fréquence par jour n'aurait pas de sens.
        "successful_per_day": round(len(successes) / span, 2) if span and span >= 1 else None,
        "changes": len(leads),
        "lead_time_median_hours": median(leads),
        "failed": len(failed),
        "change_failure_rate": round(len(failed) / len(here), 3) if here else None,
        "incidents": len(own),
        # Rétablissement après un incident déclaré : la métrique DORA.
        "incident_restore_median_hours": median(
            [hours(i["started_at"], i["restored_at"]) for i in own if i.get("restored_at")]),
        # Indicateur voisin, tiré du pipeline : ce n'est pas un rétablissement de service.
        "pipeline_recoveries": len([r for r in restored if r["environment"] == environment]),
        "pipeline_recovery_median_hours": median(
            [r["restore_time_hours"] for r in restored if r["environment"] == environment]),
    }


def documents(deployments, changes, restored, pipelines):
    """Documents d'Elasticsearch, avec un identifiant stable : une nouvelle collecte les remplace."""
    found = []
    for d in deployments:
        document = {"@timestamp": d["at"], "kind": "deployment", "environment": d["environment"], "commit": d["commit"],
                    "outcome": d["outcome"], "failed": int(d["outcome"] == "failure"), "run_id": d["run_id"]}
        if d["version"]:
            document["version"] = d["version"]
        found.append((f"deployment-{d['environment']}-{d['run_id']}-{d['attempt']}", document))
    for c in changes:
        found.append((f"change-{c['environment']}-{c['commit']}",
                      {"@timestamp": c["at"], "kind": "change", "environment": c["environment"], "commit": c["commit"],
                       "lead_time_hours": c["lead_time_hours"], "run_id": c["run_id"]}))
    for r in restored:
        found.append((f"recovery-{r['environment']}-{r['run_id']}",
                      {"@timestamp": r["at"], "kind": "pipeline_recovery", "environment": r["environment"],
                       "commit": r["commit"], "restore_time_hours": r["restore_time_hours"], "run_id": r["run_id"]}))
    for p in pipelines:
        found.append((f"pipeline-{p['run_id']}",
                      {"@timestamp": p["at"], "kind": "pipeline", "commit": p["commit"], "outcome": p["outcome"],
                       "failed": int(p["outcome"] == "failure"), "duration_minutes": p["duration_minutes"],
                       "run_id": p["run_id"]}))
    return found


def shown(value, unit=""):
    return "non mesurable" if value is None else f"{value}{unit}"


def percent(value):
    return None if value is None else round(100 * value, 1)


def markdown(report):
    rows = (("Déploiements observés (réussis)", lambda s: f"{s['deployments']} ({s['successful']})"),
            ("Période observée", lambda s: shown(s["observed_days"], " j")),
            ("**Fréquence** de déploiements réussis", lambda s: shown(s["successful_per_day"], " par jour")),
            ("**Délai de livraison** (médiane)", lambda s: shown(s["lead_time_median_hours"], " h") +
             f" sur {s['changes']} commits"),
            ("**Taux d'échec** des changements", lambda s: shown(percent(s["change_failure_rate"]), " %") +
             f" ({s['failed']} sur {s['deployments']})"),
            ("**Temps de rétablissement** après incident", lambda s: shown(s["incident_restore_median_hours"], " h") +
             f" ({s['incidents']} incident déclaré)"),
            ("Reprise du pipeline après échec (indicateur voisin)", lambda s: shown(
                s["pipeline_recovery_median_hours"], " h") + f" ({s['pipeline_recoveries']} reprise)"))
    lines = [f"Collecte du {report['collected_at']}.", "", "| Mesure | Production | Staging |", "|---|---|---|"]
    lines += [f"| {label} | " + " | ".join(value(report["summary"][e]) for e in ENVIRONMENTS) + " |"
              for label, value in rows]
    ci = report["pipeline"]
    lines += ["", f"CI sur `main` : {ci['runs']} exécutions terminées, {ci['failed']} en échec ; durée médiane "
                  f"{shown(ci['median_minutes'], ' min')}."]
    return "\n".join(lines)


# --- Accès à GitHub, à Git et à Elasticsearch ---

def commits_between(base, commit):
    out = command("git", "log", "--no-merges", "--format=%H %aI", f"{base}..{commit}")
    return [tuple(line.split(" ", 1)) for line in out.splitlines()]


def previous_version(deployment):
    """Pour le premier passage en production observé : la version publiée juste avant, faute de mieux."""
    if not deployment["version"]:
        return None
    tags = command("git", "tag", "--list", "v*", "--sort=v:refname", "--merged", deployment["commit"]).split()
    before = tags[:tags.index(deployment["version"])] if deployment["version"] in tags else []
    return before[-1] if before else None


def collect():
    ci_runs = github_items("actions/workflows/ci.yml/runs?branch=main&per_page=100", "workflow_runs")
    ci_runs = [run for run in ci_runs if run["event"] in ("push", "workflow_dispatch")]
    deployments = production_deployments(
        github_items("actions/workflows/promote.yml/runs?per_page=100", "workflow_runs"))
    for run in ci_runs:
        # filter=all : les tentatives relancées comptent aussi.
        deployments += staging_deployments(run, github_items(f"actions/runs/{run['id']}/jobs?filter=all&per_page=100",
                                                             "jobs"))
    incidents = json.loads(INCIDENTS.read_text())["incidents"]
    changes, restored = [], []
    for environment in ENVIRONMENTS:
        here = [d for d in deployments if d["environment"] == environment]
        changes += changes_of(here, commits_between, previous_version)
        restored += recoveries(here)
    pipelines = pipeline_runs(ci_runs)
    report = {
        "collected_at": datetime.now().astimezone().isoformat(timespec="seconds"),
        "summary": {e: summarize(e, deployments, changes, restored, incidents) for e in ENVIRONMENTS},
        "pipeline": {"runs": len(pipelines), "failed": sum(p["outcome"] == "failure" for p in pipelines),
                     "median_minutes": median([p["duration_minutes"] for p in pipelines])},
        "deployments": sorted(deployments, key=lambda d: instant(d["at"])),
        "recoveries": restored,
    }
    return report, documents(deployments, changes, restored, pipelines)


def send(found):
    import elk_client as client

    password = client.secrets()["DORA_PASSWORD"]
    lines = []
    for identifier, document in found:
        lines += [json.dumps({"index": {"_index": INDEX, "_id": identifier}}), json.dumps(document)]
    body = ("\n".join(lines) + "\n").encode()
    result = client.request(client.elasticsearch_url() + "/_bulk?refresh=true", "microcrm_dora", password, "POST",
                            body, {"Content-Type": "application/x-ndjson"})
    answer = client.expect(result, what="envoi dans Elasticsearch")
    if answer["errors"]:
        errors = [item["index"]["error"] for item in answer["items"] if "error" in item["index"]]
        raise SystemExit(f"ÉCHEC: documents refusés : {json.dumps(errors[:3])[:600]}")
    return len(found)


def main():
    if sys.argv[1:] not in ([], ["--index"]):
        raise SystemExit("Usage: dora_collect.py [--index]")
    report, found = collect()
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text(json.dumps(report, indent=2, ensure_ascii=False))
    print(markdown(report))
    if sys.argv[1:]:
        print(f"\n{send(found)} documents envoyés dans l'index {INDEX}.")


if __name__ == "__main__":
    main()
