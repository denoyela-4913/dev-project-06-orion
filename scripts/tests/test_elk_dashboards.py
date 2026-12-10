"""Cohérence des tableaux de bord (scripts/elk/elk_dashboards.py) avec les index, sans Kibana."""

import json
import re
import unittest
from pathlib import Path

import _chemins  # noqa: F401 (rend les modules de scripts/ importables)
import elk_dashboards as dashboards

ELASTIC = Path(__file__).resolve().parents[2] / "deploy" / "elk" / "elasticsearch"


def fields(properties, prefix=""):
    found = set()
    for name, definition in properties.items():
        if "properties" in definition:
            found |= fields(definition["properties"], f"{prefix}{name}.")
        else:
            found.add(prefix + name)
    return found


MAPPED = {
    dashboards.LOGS: fields(json.loads((ELASTIC / "template-logs.json").read_text())["template"]["mappings"]
                            ["properties"]),
    dashboards.DORA: fields(json.loads((ELASTIC / "index-dora.json").read_text())["mappings"]["properties"]),
}


class DashboardTests(unittest.TestCase):
    def test_every_field_used_is_mapped_in_the_index_of_the_panel(self):
        for item in dashboards.objects():
            if item["type"] != "visualization" or not item["references"]:
                continue
            allowed = MAPPED[item["references"][0]["id"]]
            state = json.loads(item["attributes"]["visState"])
            used = {agg["params"]["field"] for agg in state["aggs"] if "field" in agg["params"]}
            queries = [json.loads(item["attributes"]["kibanaSavedObjectMeta"]["searchSourceJSON"])["query"]["query"]]
            queries += [f["input"]["query"] for agg in state["aggs"] for f in agg["params"].get("filters", [])]
            for query in queries:
                used |= set(re.findall(r"([A-Za-z@_][\w.@]*)\s*(?::|>=|<=|<|>)", query))
            with self.subTest(panel=item["id"]):
                self.assertEqual(used - allowed, set())

    def test_identifiers_are_unique_and_every_reference_resolves(self):
        found = dashboards.objects()
        identifiers = [item["id"] for item in found if item["type"] == "visualization"]
        self.assertEqual(len(identifiers), len(set(identifiers)))
        for item in found:
            if item["type"] == "dashboard":
                panels = json.loads(item["attributes"]["panelsJSON"])
                self.assertEqual(len(panels), len(item["references"]))
                self.assertLessEqual({r["id"] for r in item["references"]}, set(identifiers))

    def test_one_object_per_line(self):
        lines = dashboards.ndjson().splitlines()
        self.assertEqual([json.loads(line)["id"] for line in lines], [item["id"] for item in dashboards.objects()])


if __name__ == "__main__":
    unittest.main()
