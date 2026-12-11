"""Tableaux de bord Kibana de MicroCRM : performance, sécurité et DORA, en objets importables (NDJSON).

Écrits en code plutôt qu'exportés à la main : ils se relisent en PR, et scripts/tests/test_elk_dashboards.py vérifie que
chaque champ utilisé existe dans les index. Visualisations « aggregation-based » de Kibana. Importés par
scripts/elk/elk_setup.py ; leur affichage est contrôlé par e2e/elk/captures.mjs.
"""

import json

LOGS, DORA = "microcrm-logs", "microcrm-dora"
FRONT = 'event.dataset : "microcrm.front.access"'
ERRORS = FRONT + " and http.response.status_code >= 400"
WRITES = FRONT + ' and http.request.method : ("POST" or "PUT" or "PATCH" or "DELETE")'


def count(identifier="1", label="Requêtes"):
    return {"id": identifier, "type": "count", "schema": "metric", "params": {"customLabel": label}}


def percentiles(identifier, field, percents, label):
    return {"id": identifier, "type": "percentiles", "schema": "metric",
            "params": {"field": field, "percents": percents, "customLabel": label}}


def median(identifier, field, label):
    return {"id": identifier, "type": "median", "schema": "metric",
            "params": {"field": field, "percents": [50], "customLabel": label}}


def average(identifier, field, label):
    return {"id": identifier, "type": "avg", "schema": "metric", "params": {"field": field, "customLabel": label}}


def over_time(identifier, label="Heure"):
    return {"id": identifier, "type": "date_histogram", "schema": "segment",
            "params": {"field": "@timestamp", "interval": "auto", "min_doc_count": 1, "customLabel": label,
                       "useNormalizedEsInterval": True, "drop_partials": False, "extended_bounds": {}}}


def terms(identifier, field, label, schema="bucket", size=10, order_by="_key"):
    return {"id": identifier, "type": "terms", "schema": schema,
            "params": {"field": field, "size": size, "order": "desc" if order_by != "_key" else "asc",
                       "orderBy": order_by, "customLabel": label}}


def by_status(identifier):
    ranges = (("2xx et 3xx", "http.response.status_code < 400"),
              ("4xx", "http.response.status_code >= 400 and http.response.status_code < 500"),
              ("5xx", "http.response.status_code >= 500"))
    return {"id": identifier, "type": "filters", "schema": "group", "params": {"filters": [
        {"input": {"query": query, "language": "kuery"}, "label": label} for label, query in ranges]}}


def chart_params(kind, y_title):
    series_type = "histogram" if kind == "histogram" else "line"
    return {
        "type": series_type, "addLegend": True, "addTooltip": True, "legendPosition": "bottom",
        "grid": {"categoryLines": False}, "times": [], "addTimeMarker": False,
        "categoryAxes": [{"id": "CategoryAxis-1", "type": "category", "position": "bottom", "show": True,
                          "scale": {"type": "linear"}, "labels": {"show": True, "truncate": 100}, "title": {}}],
        "valueAxes": [{"id": "ValueAxis-1", "name": "LeftAxis-1", "type": "value", "position": "left", "show": True,
                       "scale": {"type": "linear", "mode": "normal"}, "labels": {"show": True},
                       "title": {"text": y_title}}],
        "seriesParams": [{"show": True, "type": series_type, "data": {"id": "1", "label": y_title},
                          "mode": "stacked" if kind == "histogram" else "normal", "valueAxis": "ValueAxis-1",
                          "drawLinesBetweenPoints": True, "showCircles": True, "lineWidth": 2}],
    }


TABLE_PARAMS = {"perPage": 10, "showPartialRows": False, "showMetricsAtAllLevels": False, "showTotal": False,
                "percentageCol": ""}


def visualization(identifier, title, kind, aggs, index, query="", params=None):
    source = {"query": {"query": query, "language": "kuery"}, "filter": []}
    references = []
    if index:
        source["indexRefName"] = "kibanaSavedObjectMeta.searchSourceJSON.index"
        references = [{"name": source["indexRefName"], "type": "index-pattern", "id": index}]
    if params is None:
        params = TABLE_PARAMS if kind == "table" else chart_params(kind, aggs[0]["params"]["customLabel"])
    return {"type": "visualization", "id": identifier, "references": references, "attributes": {
        "title": title, "description": "", "uiStateJSON": "{}", "version": 1,
        "visState": json.dumps({"title": title, "type": kind, "aggs": aggs, "params": params}, ensure_ascii=False),
        "kibanaSavedObjectMeta": {"searchSourceJSON": json.dumps(source)}}}


def note(identifier, title, text):
    return visualization(identifier, title, "markdown", [], None,
                         params={"markdown": text, "fontSize": 11, "openLinksInNewTab": False})


PERFORMANCE = [
    visualization("microcrm-perf-trafic", "Requêtes par classe de code HTTP", "histogram",
                  [count(), over_time("2"), by_status("3")], LOGS, FRONT),
    visualization("microcrm-perf-duree", "Temps de réponse (ms) : médiane, p95, p99", "line",
                  [percentiles("1", "microcrm.duration_ms", [50, 95, 99], "ms"), over_time("2")], LOGS, FRONT),
    visualization("microcrm-perf-chemins", "Chemins les plus appelés et leur p95", "table",
                  [count(), percentiles("2", "microcrm.duration_ms", [95], "durée (ms)"),
                   terms("3", "url.path", "Chemin", size=10, order_by="1")], LOGS, FRONT),
    visualization("microcrm-perf-back", "Événements du back par niveau", "histogram",
                  [count(label="Événements"), over_time("2"), terms("3", "log.level", "Niveau", "group", 5, "1")],
                  LOGS, 'event.dataset : "microcrm.back"'),
]
SECURITY = [
    visualization("microcrm-secu-adresses", "Adresses les plus actives", "table",
                  [count(), terms("2", "source.ip", "Adresse IP", size=10, order_by="1")], LOGS, FRONT),
    visualization("microcrm-secu-erreurs", "Erreurs (4xx et 5xx) par adresse et par code", "table",
                  [count(label="Erreurs"), terms("2", "source.ip", "Adresse IP", size=10, order_by="1"),
                   terms("3", "http.response.status_code", "Code", size=5, order_by="1")], LOGS, ERRORS),
    visualization("microcrm-secu-refus", "Refus d'accès (403) dans le temps", "histogram",
                  [count(label="Refus"), over_time("2")], LOGS, FRONT + " and http.response.status_code : 403"),
    visualization("microcrm-secu-ecritures", "Écritures par adresse et par méthode", "table",
                  [count(label="Écritures"), terms("2", "source.ip", "Adresse IP", size=10, order_by="1"),
                   terms("3", "http.request.method", "Méthode", size=4, order_by="1")], LOGS, WRITES),
    note("microcrm-secu-limites", "À lire",
         "**Adresses IP** : données personnelles. Par un port publié de Docker Desktop, l'adresse vue est celle de la "
         "passerelle, pas celle du visiteur. Les erreurs du navigateur ne sont pas collectées."),
]
DORA_PANELS = [
    visualization("microcrm-dora-deploiements", "Déploiements par environnement (fréquence)", "histogram",
                  [count(label="Déploiements"), over_time("2", "Jour"),
                   terms("3", "environment", "Environnement", "group", 3, "1")], DORA, "kind : deployment"),
    visualization("microcrm-dora-echecs", "Déploiements et taux d'échec (0 à 1)", "table",
                  [count(label="Déploiements"), average("2", "failed", "Part en échec"),
                   terms("3", "environment", "Environnement")], DORA, "kind : deployment"),
    visualization("microcrm-dora-delai", "Délai de livraison des changements (h)", "table",
                  [count(label="Commits"), median("2", "lead_time_hours", "Délai médian (h)"),
                   terms("3", "environment", "Environnement")], DORA, "kind : change"),
    visualization("microcrm-dora-ci", "CI sur main : durée médiane (min), hors métriques DORA", "line",
                  [median("1", "duration_minutes", "Minutes"), over_time("2", "Jour")], DORA, "kind : pipeline"),
    note("microcrm-dora-limites", "À lire : démonstration",
         "**Rétablissement (MTTR)** : non mesurable tant qu'aucun incident n'est déclaré. **Taux d'échec** : "
         "déploiements du pipeline en échec seulement ; les incidents déclarés sont pris en compte par le rapport "
         "`scripts/elk/elk.sh dora`, pas par ce tableau. **Production** : très peu de déploiements, sur un cluster "
         "jetable puis sur le cloud AWS."),
]
# identifiant, titre, période affichée, panneaux
DASHBOARDS = (
    ("microcrm-performance", "MicroCRM : performance", "now-1h", PERFORMANCE),
    ("microcrm-securite", "MicroCRM : sécurité", "now-1h", SECURITY),
    ("microcrm-dora", "MicroCRM : métriques DORA", "now-30d", DORA_PANELS),
)


def dashboard(identifier, title, since, panels):
    grid, references = [], []
    for position, panel in enumerate(panels):
        key = str(position + 1)
        grid.append({"type": "visualization", "panelIndex": key, "panelRefName": f"panel_{key}",
                     "embeddableConfig": {},
                     "gridData": {"i": key, "x": 24 * (position % 2), "y": 15 * (position // 2), "w": 24, "h": 15}})
        references.append({"name": f"{key}:panel_{key}", "type": "visualization", "id": panel["id"]})
    return {"type": "dashboard", "id": identifier, "references": references, "attributes": {
        "title": title, "description": "Généré par scripts/elk/elk_dashboards.py", "version": 1,
        "panelsJSON": json.dumps(grid), "timeRestore": True, "timeFrom": since, "timeTo": "now",
        "optionsJSON": json.dumps({"useMargins": True, "hidePanelTitles": False}),
        "kibanaSavedObjectMeta": {"searchSourceJSON": json.dumps({"query": {"query": "", "language": "kuery"},
                                                                  "filter": []})}}}


def objects():
    found = []
    for identifier, title, since, panels in DASHBOARDS:
        found += panels
        found.append(dashboard(identifier, title, since, panels))
    return found


def ndjson():
    return "".join(json.dumps(item, ensure_ascii=False) + "\n" for item in objects())
