"""Contrôles d'état d'ELK (scripts/elk/elk_rapport.py), sans machine ni Docker : sur des rapports écrits à la main."""

import unittest

import _chemins  # noqa: F401 (rend les modules de scripts/ importables)
import elk_rapport as rapport


def healthy():
    return {
        "generated_at": "2026-12-07T00:00:00Z",
        "host": {"name": "ip-10-0-0-1", "uptime_seconds": 600, "max_map_count": 262144,
                 "memory_mib": {"total": 7800, "available": 3500}, "disk_used_percent": 20, "disk_free_gib": 30.0},
        "containers": [{"service": name, "state": "running", "health": "healthy", "status": "Up (healthy)"}
                       for name in sorted(rapport.EXPECTED_SERVICES)],
        "elasticsearch": {"reachable": True, "version": "9.5.7", "heap_used_percent": 40,
                          "health": {"status": "green"}, "indices": []},
        "kibana": {"reachable": True, "version": "9.5.7", "level": "available", "dashboards": ["DORA"]},
    }


def failing(report):
    return sorted(item["name"] for item in rapport.evaluate(report) if not item["ok"])


class ElkRapportTest(unittest.TestCase):
    def test_etat_sain(self):
        self.assertEqual(failing(healthy()), [])

    def test_noyau_trop_bas(self):
        report = healthy()
        report["host"]["max_map_count"] = 65530  # défaut du noyau : Elasticsearch refuse de démarrer
        self.assertEqual(failing(report), ["vm.max_map_count"])

    def test_service_manquant(self):
        report = healthy()
        report["containers"] = [item for item in report["containers"] if item["service"] != "logstash"]
        self.assertEqual(failing(report), ["quatre services présents", "services démarrés et sains"])

    def test_service_en_mauvaise_sante(self):
        report = healthy()
        report["containers"][0]["health"] = "unhealthy"
        self.assertEqual(failing(report), ["services démarrés et sains"])

    def test_grappe_rouge_et_disque_plein(self):
        report = healthy()
        report["elasticsearch"]["health"]["status"] = "red"
        report["host"]["disk_used_percent"] = 90
        self.assertEqual(failing(report), ["disque", "grappe verte ou jaune"])

    def test_elasticsearch_injoignable(self):
        report = healthy()
        report["elasticsearch"] = {"reachable": False, "error": "code 401"}
        self.assertEqual(failing(report), ["Elasticsearch répond", "grappe verte ou jaune", "tas Java"])

    def test_kibana_indisponible(self):
        report = healthy()
        report["kibana"] = {"reachable": True, "level": "degraded"}
        self.assertEqual(failing(report), ["Kibana disponible"])

    def test_rendu_markdown_signale_les_echecs_sans_mot_de_passe(self):
        report = healthy()
        report["host"]["max_map_count"] = 1
        report["checks"] = rapport.evaluate(report)
        report["ok"] = False
        text = rapport.markdown(report)
        self.assertIn("à examiner", text)
        self.assertIn("**ÉCHEC**", text)
        self.assertIn("tableau de bord : DORA", text)
        self.assertNotIn("PASSWORD", text)


if __name__ == "__main__":
    unittest.main()
