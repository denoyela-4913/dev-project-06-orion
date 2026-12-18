"""Garde-fou de scripts/lib/lib_aws.sh : chargée seule, elle ne lance rien (ni aws, ni gh) et donne ce que les scripts
de session attendent d'elle. Le comportement des fonctions est vérifié par les tests de chaque script qui la charge."""

import subprocess
import tempfile
import unittest
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent / "lib" / "lib_aws.sh"
FUNCTIONS = "log step fail github digests open_journal open_detail aws_names deadline write_deadline " \
            "clear_deadline duration_hours new_deadline check_staging cmd_expire cmd_abandon cmd_extend cmd_status"


class LibAwsTest(unittest.TestCase):
    def test_chargee_seule_ne_lance_aucune_commande_et_definit_ses_fonctions(self):
        with tempfile.TemporaryDirectory() as folder:
            marker = Path(folder) / "appel"
            for command in ("aws", "gh", "terraform"):
                (Path(folder) / command).write_text(f"#!/bin/sh\necho {command} >> '{marker}'\n")
                (Path(folder) / command).chmod(0o755)
            result = subprocess.run(["bash", "-c", f'set -eu; . "{LIB}"; declare -F {FUNCTIONS} >/dev/null'],
                                    capture_output=True, text=True, check=False, env={"PATH": f"{folder}:/usr/bin:/bin"})
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(marker.exists(), "la bibliothèque a lancé une commande au chargement")


if __name__ == "__main__":
    unittest.main()
