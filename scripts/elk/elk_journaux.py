#!/usr/bin/env python3
"""But: résumer les journaux de MicroCRM reçus par ELK, en un rapport lisible (Markdown) ou exploitable (JSON).

Usage (sur la machine d'ELK ; lancé par le rôle Ansible elk_rapport) :
  elk_journaux.py [json|markdown]     défaut : json
Le rapport porte sur tout ce qu'Elasticsearch a gardé. Il contient les adresses IP des clients : il ne se publie pas.
Aucun mot de passe n'est affiché ni écrit. Bibliothèque standard seule ; chemins fixes.
"""

import json
import sys

import elk_client as client

INDEX = "logs-microcrm.*-*"
TOP = 10
STATUS_CLASSES = ("2xx", "3xx", "4xx", "5xx")


def top(field, size=TOP):
    return {"terms": {"field": field, "size": size}}


def query():
    """Une seule requête, en agrégations : aucun événement n'est rapatrié."""
    status = "http.response.status_code"
    return {
        "size": 0,
        "track_total_hits": True,
        "aggs": {
            "debut": {"min": {"field": "@timestamp"}},
            "fin": {"max": {"field": "@timestamp"}},
            "jeux": top("event.dataset", 20),
            "acces": {
                "filter": {"term": {"event.dataset": "microcrm.front.access"}},
                "aggs": {
                    "classes": {"range": {"field": status, "ranges": [
                        {"key": name, "from": int(name[0]) * 100, "to": int(name[0]) * 100 + 100}
                        for name in STATUS_CLASSES]}},
                    "durees": {"percentiles": {"field": "microcrm.duration_ms", "percents": [50, 95, 99]}},
                    "chemins": top("url.path"),
                    "clients": top("source.ip"),
                },
            },
            "back": {
                "filter": {"bool": {"filter": [{"term": {"event.dataset": "microcrm.back"}},
                                               {"term": {"log.level": "error"}}]}},
                "aggs": {"erreurs": top("error.type")},
            },
        },
    }


def counts(aggregation):
    return {bucket["key"]: bucket["doc_count"] for bucket in aggregation.get("buckets", [])}


def summarize(response):
    aggregations = response.get("aggregations", {})
    access = aggregations.get("acces", {})
    back = aggregations.get("back", {})
    durations = access.get("durees", {}).get("values", {})
    return {
        "events": response["hits"]["total"]["value"],
        "period": {"from": aggregations.get("debut", {}).get("value_as_string"),
                   "to": aggregations.get("fin", {}).get("value_as_string")},
        "datasets": counts(aggregations.get("jeux", {})),
        "access": {
            "requests": access.get("doc_count", 0),
            "status": counts(access.get("classes", {})),
            "duration_ms": {f"p{percent}": durations.get(f"{percent}.0") for percent in (50, 95, 99)},
            "paths": counts(access.get("chemins", {})),
            "clients": counts(access.get("clients", {})),
        },
        "back_errors": {"count": back.get("doc_count", 0), "types": counts(back.get("erreurs", {}))},
    }


def table(title, header, rows):
    lines = [f"## {title}", ""]
    if not rows:
        return lines + ["Aucune donnée.", ""]
    lines += [f"| {header} | Nombre |", "|---|---:|"]
    # Un chemin d'URL vient du client : une barre verticale casserait le tableau.
    lines += [f"| {str(name).replace('|', '%7C')} | {value} |" for name, value in rows.items()]
    return lines + [""]


def markdown(summary):
    lines = ["# Journaux de MicroCRM", ""]
    if not summary["events"]:
        return "\n".join(lines + ["Aucun journal reçu : vérifier la collecte (scripts/aws/elk_aws.sh connect).", ""])
    access = summary["access"]
    lines += [f"- Événements : {summary['events']}",
              f"- Période (UTC) : du {summary['period']['from']} au {summary['period']['to']}",
              "- Ce fichier contient les adresses IP des clients : ne pas le publier ni le commiter.", ""]
    lines += table("Événements par jeu de données", "Jeu", summary["datasets"])
    lines += table("Réponses HTTP du front", "Classe", access["status"] if access["requests"] else {})
    lines += ["## Durée des requêtes (ms)", "", "| p50 | p95 | p99 |", "|---:|---:|---:|",
              "| " + " | ".join("-" if value is None else str(round(value, 1))
                              for value in access["duration_ms"].values()) + " |", ""]
    lines += table("Chemins les plus demandés", "Chemin", access["paths"])
    lines += table("Adresses des clients", "Adresse", access["clients"])
    lines += [f"## Erreurs du back : {summary['back_errors']['count']}", ""]
    if summary["back_errors"]["count"]:
        lines += table("Types d'erreur", "Type", summary["back_errors"]["types"])
    return "\n".join(lines)


def main(arguments):
    form = arguments[0] if arguments else "json"
    if form not in ("json", "markdown"):
        raise SystemExit("Usage : elk_journaux.py [json|markdown]")
    password = client.secrets()["ELASTIC_PASSWORD"]
    url = f"{client.elasticsearch_url()}/{INDEX}/_search?allow_no_indices=true"
    summary = summarize(client.expect(client.request(url, "elastic", password, "POST", query()),
                                      what="lecture des journaux"))
    print(markdown(summary) if form == "markdown" else json.dumps(summary, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main(sys.argv[1:])
