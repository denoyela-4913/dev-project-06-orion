"""Calculs du dimensionnement d'ELK (scripts/elk/elk_sizing.py), sans pile ni application."""

import unittest

import _chemins  # noqa: F401 (rend les modules de scripts/ importables)
import elk_sizing as sizing


class StepsTests(unittest.TestCase):
    def test_steps_are_read_in_order(self):
        self.assertEqual(sizing.parse_steps("10:1200 100:600"), [(10, 1200), (100, 600)])

    def test_empty_or_null_steps_are_refused(self):
        for text in ("", "0:10", "10:0"):
            with self.subTest(text=text), self.assertRaises(ValueError):
                sizing.parse_steps(text)


class EstimateTests(unittest.TestCase):
    def test_disk_grows_with_rate_size_and_retention(self):
        # 10 événements par seconde, 270 octets, 8 jours : 1,87 Go de données.
        self.assertEqual(sizing.disk_estimate_gb(10, 270, 8, 1.0, 0), 1.9)
        self.assertEqual(sizing.disk_estimate_gb(100, 270, 8, 1.0, 0), 18.7)

    def test_headroom_and_fixed_needs_are_added(self):
        self.assertEqual(sizing.disk_estimate_gb(10, 270, 8, 0.75, 2), 4.5)


class WatermarkTests(unittest.TestCase):
    def test_only_the_allocation_watermarks_are_kept(self):
        settings = {"cluster.routing.allocation.disk.watermark.high": "90%",
                    "indices.merge.disk.watermark.high": "95%",
                    "cluster.routing.allocation.disk.watermark.flood_stage.frozen": "95%"}
        self.assertEqual(sizing.disk_watermarks(settings), {"high": "90%"})


class TrafficTests(unittest.TestCase):
    def test_two_percent_are_refused_writes_and_nothing_else_writes(self):
        found = [sizing.random_request(draw) for draw in range(100)]
        writes = [(headers, data) for _, headers, data in found if data is not None]
        self.assertEqual(len(writes), 2)
        # Origine étrangère : l'écriture est refusée, la base ne grossit pas pendant l'essai.
        self.assertTrue(all(headers["Origin"] == "http://ailleurs.example" for headers, _ in writes))

    def test_numeric_ids_and_assets_vary(self):
        ids = {sizing.random_request(70)[0] for _ in range(20)}
        assets = {sizing.random_request(85)[0] for _ in range(20)}
        self.assertGreater(len(ids), 1)
        self.assertGreater(len(assets), 1)
        self.assertRegex(next(iter(ids)), r"^/api/persons/\d{5,7}$")


class VerdictTests(unittest.TestCase):
    def test_a_clean_run_has_no_problem(self):
        self.assertEqual(sizing.verdict(100, 100, 12.0, 0, 0), [])

    def test_loss_lag_and_restarts_are_each_reported(self):
        self.assertEqual(len(sizing.verdict(100, 99, 61.0, 1, 0)), 3)
        self.assertEqual(len(sizing.verdict(100, 100, 5.0, 0, 1)), 1)


if __name__ == "__main__":
    unittest.main()
