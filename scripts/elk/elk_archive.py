#!/usr/bin/env python3
"""But: sortir d'ELK les données à garder avant de le détruire, et les remettre dans un nouvel ELK.

Usage (sur la machine d'ELK ; lancé par scripts/elk/elk.sh et, sur AWS, par scripts/aws/elk_aws.sh) :
  elk_archive.py export    écrit l'archive dans artifacts/elk-archive/
  elk_archive.py import    envoie dans Elasticsearch et Kibana l'archive posée dans artifacts/elk-archive/
Contenu de l'archive : tous les journaux (logs.ndjson.gz), les mesures DORA (dora.ndjson.gz), les tableaux de bord avec
leurs retouches faites dans Kibana (tableaux-de-bord.ndjson) et les nombres de chacun (manifest.json).
Les journaux contiennent des adresses IP : une archive ne se publie pas et ne se commite pas.

Les journaux sont réimportés dans les flux logs-microcrm.*-archive : les tableaux de bord les lisent avec les autres,
mais la conservation de 7 jours (deploy/elk/elasticsearch/ilm-logs.json) ne les supprime pas.
Un import relancé ne double rien : un document déjà présent est laissé tel quel.
Aucun mot de passe n'est affiché ni écrit. Bibliothèque standard seule ; chemins fixes.
"""

import copy
import gzip
import io
import json
import os
import re
import sys
from datetime import datetime, timezone

import elk_client as client

DIRECTORY = client.ELK.parents[1] / "artifacts" / "elk-archive"
LOGS, DORA, DASHBOARDS, MANIFEST = "logs.ndjson.gz", "dora.ndjson.gz", "tableaux-de-bord.ndjson", "manifest.json"
PAGE = 2000
BACKING_INDEX = re.compile(r"^\.ds-(logs-microcrm\..+)-\d{4}\.\d{2}\.\d{2}-\d{6}$")


def stream_of(index):
    """Flux de données d'un journal, d'après le nom de son index sous-jacent (.ds-<flux>-<date>-<numéro>)."""
    found = BACKING_INDEX.match(index)
    if not found:
        raise SystemExit(f"ÉCHEC: index de journaux inattendu : {index}")
    return found.group(1)


def archive_stream(stream):
    return stream.rsplit("-", 1)[0] + "-archive"


def archive_template(template):
    """Le modèle des journaux courants, pour les flux d'archive : mêmes champs, aucune suppression."""
    archive = copy.deepcopy(template)
    archive["_meta"] = {"description": "Journaux de MicroCRM réimportés d'une archive : jamais supprimés"}
    archive["index_patterns"] = ["logs-microcrm.*-archive"]
    archive["priority"] = template["priority"] + 1
    del archive["template"]["settings"]["index.lifecycle.name"]
    return archive


def expect(result, *codes, what):
    return client.expect(result, *codes, what=what)


def search(call, pattern):
    """Tous les documents des index désignés, page par page (« scroll »)."""
    path = f"/{pattern}/_search?scroll=5m&ignore_unavailable=true&allow_no_indices=true"
    page = expect(call("es", "POST", path, {"size": PAGE, "sort": ["_doc"]}), what=f"lecture de {pattern}")
    scroll = page.get("_scroll_id")
    while page["hits"]["hits"]:
        yield from page["hits"]["hits"]
        page = expect(call("es", "POST", "/_search/scroll", {"scroll": "5m", "scroll_id": scroll}),
                      what=f"suite de {pattern}")
        scroll = page.get("_scroll_id", scroll)
    if scroll:
        call("es", "DELETE", "/_search/scroll", {"scroll_id": scroll})


def private(path):
    """Fichier créé lisible par son seul propriétaire : il peut contenir des adresses IP."""
    return os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb")


def write_documents(path, documents):
    count = 0
    with private(path) as raw, gzip.GzipFile(fileobj=raw, mode="wb") as packed, \
            io.TextIOWrapper(packed, encoding="utf-8") as out:
        for document in documents:
            out.write(json.dumps(document, ensure_ascii=False) + "\n")
            count += 1
    return count


def read_documents(path):
    with gzip.open(path, "rt", encoding="utf-8") as lines:
        for line in lines:
            yield json.loads(line)


def export_all(call, directory):
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    logs = ({"stream": stream_of(hit["_index"]), "id": hit["_id"], "source": hit["_source"]}
            for hit in search(call, "logs-microcrm.*-*"))
    dora = ({"id": hit["_id"], "source": hit["_source"]} for hit in search(call, "dora-microcrm"))
    manifest = {"exported_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "logs": write_documents(directory / LOGS, logs), "dora": write_documents(directory / DORA, dora)}
    found = expect(call("kibana", "POST", "/api/saved_objects/_export",
                        {"type": ["dashboard"], "includeReferencesDeep": True, "excludeExportDetails": True},
                        {"kbn-xsrf": "true"}), what="export des tableaux de bord")
    # Un seul objet : la réponse est un JSON valide, déjà décodé.
    objects = (json.dumps(found, ensure_ascii=False) if isinstance(found, dict) else found).strip().splitlines()
    with private(directory / DASHBOARDS) as out:
        out.write("".join(line + "\n" for line in objects).encode())
    manifest["saved_objects"] = len(objects)
    with private(directory / MANIFEST) as out:
        out.write((json.dumps(manifest, indent=2) + "\n").encode())
    return manifest


def bulk_result(response):
    """Retourne (créés, déjà présents) ; tout autre refus arrête."""
    statuses = [item["create"] for item in response["items"]]
    refused = [item for item in statuses if item["status"] not in (201, 409)]
    if refused:
        raise SystemExit(f"ÉCHEC: {len(refused)} documents refusés : {str(refused[0].get('error'))[:500]}")
    created = sum(item["status"] == 201 for item in statuses)
    return created, len(statuses) - created


def send(call, actions):
    """Envoie des paires (action « create », document) par paquets."""
    created = existing = 0
    batch = []

    def flush():
        body = "".join(json.dumps(line, ensure_ascii=False) + "\n" for line in batch).encode()
        response = expect(call("es", "POST", "/_bulk", body, {"Content-Type": "application/x-ndjson"}),
                          what="envoi des documents")
        batch.clear()
        return bulk_result(response)

    for index, identifier, source in actions:
        batch.extend(({"create": {"_index": index, "_id": identifier}}, source))
        if len(batch) >= 2 * PAGE:
            new, old = flush()
            created, existing = created + new, existing + old
    if batch:
        new, old = flush()
        created, existing = created + new, existing + old
    return created, existing


def archived(documents):
    for document in documents:
        source = document["source"]
        if "namespace" in source.get("data_stream", {}):
            source["data_stream"]["namespace"] = "archive"
        yield archive_stream(document["stream"]), document["id"], source


def check_complete(directory):
    """Un fichier absent ou tronqué se voit avant le premier envoi."""
    if not (directory / MANIFEST).is_file():
        raise SystemExit(f"ÉCHEC: pas d'archive : {MANIFEST} absent")
    manifest = json.loads((directory / MANIFEST).read_text())
    for name, key in ((LOGS, "logs"), (DORA, "dora")):
        if not (directory / name).is_file():
            raise SystemExit(f"ÉCHEC: archive incomplète : {name} absent")
        count = sum(1 for _ in read_documents(directory / name))
        if count != manifest[key]:
            raise SystemExit(f"ÉCHEC: archive incomplète : {name} contient {count} documents sur {manifest[key]}")


def import_all(call, directory, template):
    check_complete(directory)
    expect(call("es", "PUT", "/_index_template/logs-microcrm-archive", archive_template(template)),
           what="modèle des journaux d'archive")
    counts = {"logs": send(call, archived(read_documents(directory / LOGS))),
              "dora": send(call, (("dora-microcrm", item["id"], item["source"])
                                  for item in read_documents(directory / DORA))),
              "saved_objects": 0}
    dashboards = directory / DASHBOARDS
    # Fichier retiré de l'archive : les tableaux de bord en place (ceux du code) sont gardés.
    if dashboards.is_file():
        body, headers = client.saved_objects_form(dashboards.read_text())
        imported = expect(call("kibana", "POST", "/api/saved_objects/_import?overwrite=true", body, headers),
                          what="import des tableaux de bord")
        if not imported.get("success"):
            raise SystemExit(f"ÉCHEC: import des tableaux de bord : {json.dumps(imported.get('errors'))[:1500]}")
        counts["saved_objects"] = imported["successCount"]
    return counts


def connection():
    password = client.secrets()["ELASTIC_PASSWORD"]
    urls = {"es": client.elasticsearch_url(), "kibana": client.kibana_url()}

    def call(service, method, path, body=None, headers=None):
        return client.request(urls[service] + path, "elastic", password, method, body, headers, timeout=300)

    return call


def main(arguments):
    if arguments == ["export"]:
        manifest = export_all(connection(), DIRECTORY)
        print(f"Export : {manifest['logs']} journaux, {manifest['dora']} mesures DORA, "
              f"{manifest['saved_objects']} objets Kibana.")
    elif arguments == ["import"]:
        template = json.loads((client.ELK / "elasticsearch" / "template-logs.json").read_text())
        counts = import_all(connection(), DIRECTORY, template)
        for key, label in (("logs", "journaux"), ("dora", "mesures DORA")):
            print(f"Import : {counts[key][0]} {label} ajoutés, {counts[key][1]} déjà présents.")
        print(f"Import : {counts['saved_objects']} objets Kibana.")
    else:
        raise SystemExit("Usage: elk_archive.py <export|import>")


if __name__ == "__main__":
    main(sys.argv[1:])
