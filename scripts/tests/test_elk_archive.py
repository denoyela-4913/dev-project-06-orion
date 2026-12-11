"""Tests de l'export et de l'import des données d'ELK (scripts/elk/elk_archive.py), sans Elasticsearch ni Kibana.

Lancés par python3 -m unittest discover -s scripts/tests.
"""

import json
import tempfile
import unittest
from pathlib import Path

import _chemins  # noqa: F401 (rend les modules de scripts/ importables)
import elk_archive

TEMPLATE = Path(__file__).resolve().parents[2] / "deploy" / "elk" / "elasticsearch" / "template-logs.json"
FRONT = ".ds-logs-microcrm.front-default-2026.12.10-000001"


def hit(index, identifier, **source):
    return {"_index": index, "_id": identifier, "_source": source, "sort": [1]}


class FakeElk:
    """Répond comme Elasticsearch et Kibana : deux pages de journaux, une de DORA ; garde ce qu'il reçoit."""

    def __init__(self, existing=()):
        self.pages = {"logs-microcrm": [[hit(FRONT, "a", message="un", data_stream={"namespace": "default"})],
                                        [hit(FRONT, "b", message="deux")], []],
                      "dora-microcrm": [[hit("dora-microcrm", "d1", kind="deployment")], []]}
        self.existing = set(existing)
        self.sent = []

    def __call__(self, service, method, path, body=None, headers=None):
        self.sent.append((service, method, path, body))
        if path.startswith("/logs-microcrm") and "scroll=" in path:
            return 200, {"_scroll_id": "logs-microcrm", "hits": {"hits": self.pages["logs-microcrm"].pop(0)}}
        if path.startswith("/dora-microcrm") and "scroll=" in path:
            return 200, {"_scroll_id": "dora-microcrm", "hits": {"hits": self.pages["dora-microcrm"].pop(0)}}
        if path == "/_search/scroll" and method == "POST":
            return 200, {"_scroll_id": body["scroll_id"], "hits": {"hits": self.pages[body["scroll_id"]].pop(0)}}
        if path == "/_search/scroll":
            return 200, {}
        if path == "/api/saved_objects/_export":
            return 200, '{"type":"dashboard","id":"x"}\n{"type":"visualization","id":"y"}'
        if path.startswith("/_bulk"):
            actions = [json.loads(line) for line in body.decode().splitlines()[::2]]
            items = []
            for action in actions:
                created = action["create"]["_id"] not in self.existing
                self.existing.add(action["create"]["_id"])
                items.append({"create": {"status": 201 if created else 409}})
            return 200, {"errors": any(i["create"]["status"] != 201 for i in items), "items": items}
        if path.startswith("/api/saved_objects/_import"):
            return 200, {"success": True, "successCount": 2}
        return 200, {"acknowledged": True}


class Noms(unittest.TestCase):
    def test_le_flux_se_lit_dans_le_nom_de_l_index_sous_jacent(self):
        self.assertEqual(elk_archive.stream_of(FRONT), "logs-microcrm.front-default")

    def test_un_index_inattendu_est_refuse(self):
        with self.assertRaises(SystemExit):
            elk_archive.stream_of("autre-chose")

    def test_les_journaux_reimportes_vont_dans_l_espace_archive(self):
        for stream in ("logs-microcrm.front-default", "logs-microcrm.front-archive"):
            with self.subTest(stream=stream):
                self.assertEqual(elk_archive.archive_stream(stream), "logs-microcrm.front-archive")

    def test_le_modele_d_archive_ne_supprime_jamais(self):
        template = json.loads(TEMPLATE.read_text())
        archive = elk_archive.archive_template(template)
        self.assertEqual(archive["index_patterns"], ["logs-microcrm.*-archive"])
        self.assertGreater(archive["priority"], template["priority"])
        self.assertNotIn("index.lifecycle.name", archive["template"]["settings"])
        self.assertEqual(archive["template"]["mappings"], template["template"]["mappings"])
        # Le modèle des journaux courants n'est pas modifié au passage.
        self.assertIn("index.lifecycle.name", template["template"]["settings"])


class AllerRetour(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.directory = Path(folder.name) / "archive"

    def export(self):
        elk = FakeElk()
        return elk_archive.export_all(elk, self.directory), elk

    def test_export_ecrit_tout_ce_qui_a_ete_lu(self):
        manifest, _ = self.export()
        self.assertEqual((manifest["logs"], manifest["dora"], manifest["saved_objects"]), (2, 1, 2))
        self.assertEqual(json.loads((self.directory / "manifest.json").read_text()), manifest)
        self.assertEqual(sorted(path.name for path in self.directory.iterdir()),
                         ["dora.ndjson.gz", "logs.ndjson.gz", "manifest.json", "tableaux-de-bord.ndjson"])

    def test_les_fichiers_ne_sont_lisibles_que_par_leur_proprietaire(self):
        # Les journaux contiennent des adresses IP.
        self.export()
        for path in self.directory.iterdir():
            with self.subTest(path=path.name):
                self.assertEqual(path.stat().st_mode & 0o077, 0)

    def test_import_renvoie_les_memes_documents(self):
        self.export()
        elk = FakeElk()
        counts = elk_archive.import_all(elk, self.directory, json.loads(TEMPLATE.read_text()))
        self.assertEqual(counts, {"logs": (2, 0), "dora": (1, 0), "saved_objects": 2})
        bulk = [json.loads(line) for _, _, path, body in elk.sent if path.startswith("/_bulk")
                for line in body.decode().splitlines()]
        self.assertEqual(bulk[0], {"create": {"_index": "logs-microcrm.front-archive", "_id": "a"}})
        self.assertEqual(bulk[1], {"message": "un", "data_stream": {"namespace": "archive"}})
        self.assertIn({"create": {"_index": "dora-microcrm", "_id": "d1"}}, bulk)
        paths = [path for _, _, path, _ in elk.sent]
        self.assertLess(paths.index("/_index_template/logs-microcrm-archive"),
                        next(i for i, path in enumerate(paths) if path.startswith("/_bulk")))

    def test_import_relance_ne_double_rien(self):
        self.export()
        counts = elk_archive.import_all(FakeElk(existing=("a", "b", "d1")), self.directory,
                                        json.loads(TEMPLATE.read_text()))
        self.assertEqual((counts["logs"], counts["dora"]), ((0, 2), (0, 1)))

    def test_un_dossier_sans_tableaux_de_bord_garde_ceux_en_place(self):
        self.export()
        (self.directory / "tableaux-de-bord.ndjson").unlink()
        elk = FakeElk()
        counts = elk_archive.import_all(elk, self.directory, json.loads(TEMPLATE.read_text()))
        self.assertEqual(counts["saved_objects"], 0)
        self.assertFalse(any(path.startswith("/api/") for _, _, path, _ in elk.sent))

    def test_une_archive_incomplete_est_refusee_avant_tout_envoi(self):
        self.export()
        (self.directory / "logs.ndjson.gz").unlink()
        elk = FakeElk()
        with self.assertRaises(SystemExit):
            elk_archive.import_all(elk, self.directory, json.loads(TEMPLATE.read_text()))
        self.assertEqual(elk.sent, [])

    def test_un_refus_d_elasticsearch_arrete(self):
        with self.assertRaises(SystemExit):
            elk_archive.bulk_result({"errors": True, "items": [{"create": {"status": 400, "error": "mappage"}}]})


if __name__ == "__main__":
    unittest.main()
