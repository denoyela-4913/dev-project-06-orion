"""Tests du rapport des journaux de l'application (scripts/elk/elk_journaux.py), sans Elasticsearch.

Lancés par python3 -m unittest discover -s scripts/tests.
"""

import json
import unittest
from pathlib import Path

import _chemins  # noqa: F401 (rend les modules de scripts/ importables)
import elk_journaux

TEMPLATE = Path(__file__).resolve().parents[2] / "deploy" / "elk" / "elasticsearch" / "template-logs.json"

RESPONSE = {
    "hits": {"total": {"value": 120, "relation": "eq"}},
    "aggregations": {
        "debut": {"value": 1.0, "value_as_string": "2026-12-10T10:00:00.000Z"},
        "fin": {"value": 2.0, "value_as_string": "2026-12-10T11:00:00.000Z"},
        "jeux": {"buckets": [{"key": "microcrm.front.access", "doc_count": 100},
                             {"key": "microcrm.back", "doc_count": 20}]},
        "acces": {
            "doc_count": 100,
            "classes": {"buckets": [{"key": "2xx", "doc_count": 90}, {"key": "3xx", "doc_count": 0},
                                    {"key": "4xx", "doc_count": 7}, {"key": "5xx", "doc_count": 3}]},
            "durees": {"values": {"50.0": 4.2, "95.0": 31.0, "99.0": 80.5}},
            "chemins": {"buckets": [{"key": "/api/persons", "doc_count": 60}]},
            "clients": {"buckets": [{"key": "203.0.113.7", "doc_count": 100}]},
        },
        "back": {"doc_count": 2, "erreurs": {"buckets": [{"key": "java.lang.IllegalStateException", "doc_count": 2}]}},
    },
}


def mapped_fields(properties, prefix=""):
    for name, definition in properties.items():
        if "properties" in definition:
            yield from mapped_fields(definition["properties"], f"{prefix}{name}.")
        else:
            yield prefix + name


def queried_fields(node):
    if isinstance(node, dict):
        if isinstance(node.get("field"), str):
            yield node["field"]
        for key, value in node.items():
            if key in ("term", "terms", "range") and isinstance(value, dict) and "field" not in value:
                yield from value
            else:
                yield from queried_fields(value)
    elif isinstance(node, list):
        for item in node:
            yield from queried_fields(item)


class QueryTest(unittest.TestCase):
    def test_every_queried_field_is_mapped(self):
        # Le modèle d'index n'indexe que les champs déclarés (dynamic: false) : un champ mal nommé donnerait un rapport
        # vide, sans erreur.
        template = json.loads(TEMPLATE.read_text())
        mapped = set(mapped_fields(template["template"]["mappings"]["properties"]))
        queried = set(queried_fields(elk_journaux.query()))
        self.assertTrue(queried)
        self.assertEqual(queried - mapped, set())


class SummaryTest(unittest.TestCase):
    def test_summary_keeps_the_counts(self):
        summary = elk_journaux.summarize(RESPONSE)
        self.assertEqual(summary["events"], 120)
        self.assertEqual(summary["period"], {"from": "2026-12-10T10:00:00.000Z", "to": "2026-12-10T11:00:00.000Z"})
        self.assertEqual(summary["datasets"]["microcrm.back"], 20)
        self.assertEqual(summary["access"]["status"], {"2xx": 90, "3xx": 0, "4xx": 7, "5xx": 3})
        self.assertEqual(summary["access"]["duration_ms"], {"p50": 4.2, "p95": 31.0, "p99": 80.5})
        self.assertEqual(summary["access"]["paths"], {"/api/persons": 60})
        self.assertEqual(summary["access"]["clients"], {"203.0.113.7": 100})
        self.assertEqual(summary["back_errors"], {"count": 2, "types": {"java.lang.IllegalStateException": 2}})

    def test_markdown_shows_the_figures(self):
        text = elk_journaux.markdown(elk_journaux.summarize(RESPONSE))
        for expected in ("120", "microcrm.front.access", "5xx", "31.0", "/api/persons", "203.0.113.7",
                         "java.lang.IllegalStateException"):
            self.assertIn(expected, text)

    def test_no_error_means_no_error_table(self):
        summary = elk_journaux.summarize(RESPONSE)
        summary["back_errors"] = {"count": 0, "types": {}}
        text = elk_journaux.markdown(summary)
        self.assertIn("## Erreurs du back : 0", text)
        self.assertNotIn("Types d'erreur", text)

    def test_no_event_is_said_plainly(self):
        empty = {"hits": {"total": {"value": 0}}, "aggregations": {}}
        text = elk_journaux.markdown(elk_journaux.summarize(empty))
        self.assertIn("Aucun journal reçu", text)


if __name__ == "__main__":
    unittest.main()
