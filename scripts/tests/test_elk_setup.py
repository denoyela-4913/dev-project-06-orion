"""Attente de l'authentification d'Elasticsearch (scripts/elk/elk_setup.py), sans Elasticsearch."""

import unittest

import _chemins  # noqa: F401 (rend les modules de scripts/ importables)
import elk_setup


class WaitUntilAuthenticatedTest(unittest.TestCase):
    def test_attend_la_fin_du_503_puis_continue(self):
        codes = iter([503, 503, 200])
        waits = []
        elk_setup.wait_until_authenticated("x", request=lambda *a, **k: (next(codes), {}), sleep=waits.append)
        self.assertEqual(len(waits), 2)

    def test_abandonne_apres_les_essais(self):
        with self.assertRaises(SystemExit) as error:
            elk_setup.wait_until_authenticated("x", attempts=3, delay=1, request=lambda *a, **k: (503, {}),
                                               sleep=lambda _: None)
        self.assertIn("dernier code 503", str(error.exception))


if __name__ == "__main__":
    unittest.main()
