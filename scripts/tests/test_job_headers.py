"""Gabarit des scripts de job de la CI : un en-tête qui dit le but, le scénario et l'usage, aux noms des journaux.

Ces scripts ne se lancent pas ici (Docker, Helm, Terraform, cluster) : leurs en-têtes et leurs titres sont lus.
"""

import re
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent
JOBS = sorted(path for path in (SCRIPTS / "ci").glob("*.sh") if not path.name.startswith("lib_")) + [
    SCRIPTS / "qualite" / "ci_test.sh"  # test-front et test-back
]
LIBRARIES = ("lib_log.sh", "lib_ci.sh", "lib_dev.sh")


def parts(path):
    text = path.read_text()
    return text, text.split("set -euo pipefail")[0], re.findall(r'^\s*title "(.*)"$', text, re.MULTILINE)


class JobHeaderTests(unittest.TestCase):
    def test_every_job_script_says_its_purpose_and_its_usage(self):
        for path in JOBS:
            with self.subTest(script=path.name):
                header = parts(path)[1]
                self.assertIn("# But:", header)
                self.assertIn("# Usage:", header)

    def test_a_script_with_steps_lists_them_in_order_under_Scénario(self):
        for path in JOBS:
            text, header, titles = parts(path)
            if not titles:
                continue
            with self.subTest(script=path.name):
                self.assertIn("# Scénario", header)
                positions = [header.find(title) for title in titles]
                missing = [title for title, place in zip(titles, positions) if place == -1]
                self.assertEqual(missing, [], "titres absents de l'en-tête")
                self.assertEqual(positions, sorted(positions), "ordre différent de celui du journal")

    def test_coverage_keeps_the_log_of_its_job_out_of_the_tests_it_runs(self):
        text = (SCRIPTS / "ci" / "coverage.sh").read_text()
        self.assertRegex(text, r"env -u LOG_RECAP_FILE -u LOG_RECAP_OWNER -u GITHUB_STEP_SUMMARY python3 -m unittest")

    def test_every_title_reads_subject_colon_action(self):
        for path in JOBS:
            for title in parts(path)[2]:
                with self.subTest(script=path.name, title=title):
                    self.assertRegex(title, r"^\S.* : \S")

    def test_a_script_with_steps_uses_the_log_library_and_closes_its_step_in_its_own_trap(self):
        for path in JOBS:
            text, _, titles = parts(path)
            if not titles:
                continue
            with self.subTest(script=path.name):
                self.assertTrue(any(library in text for library in LIBRARIES), "bibliothèque de journal non incluse")
                if re.search(r"^\s*trap\b", text, re.MULTILINE):
                    # compose_cleanup (lib_ci.sh) appelle log_finish.
                    self.assertTrue("log_finish" in text or "compose_cleanup" in text,
                                    "un trap EXIT doit appeler log_finish")

    def test_the_log_functions_are_defined_once_in_the_library(self):
        for path in JOBS + sorted((SCRIPTS / "ci").glob("lib_*.sh")):
            with self.subTest(script=path.name):
                self.assertNotRegex(path.read_text(), r"^(fail|pass|title|end)\(\)", "à retirer : lib_log.sh les définit")


if __name__ == "__main__":
    unittest.main()
