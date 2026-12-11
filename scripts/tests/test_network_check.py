"""Essai de la règle réseau de la base (scripts/essais/essai_reseau.sh) : il ne réussit pas pour de mauvaises raisons.

`kubectl` est remplacé par un faux programme qui joue le cluster : base debout ou arrêtée, règle appliquée ou non.
"""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "essais" / "essai_reseau.sh"
# $FAKE contient un fichier par panne ; « base » compte les connexions du back, pour une base qui tombe en cours d'essai.
FAKE_KUBECTL = '''#!/bin/sh
case "$*" in
  *deployment/microcrm-back*"microcrm-db 5432")
    [ -e "$FAKE/base_arretee" ] && exit 1
    echo . >>"$FAKE/base"
    [ -e "$FAKE/base_tombe" ] && [ "$(wc -l <"$FAKE/base")" -gt 1 ] && exit 1
    exit 0 ;;
  *deployment/microcrm-front*"microcrm-db 5432")
    [ -e "$FAKE/sans_regle" ] && [ ! -e "$FAKE/base_arretee" ] && exit 0
    exit 1 ;;
  *deployment/microcrm-front*getent*) [ ! -e "$FAKE/sans_dns" ] ;;
  *deployment/microcrm-front*"microcrm-back 8080") [ ! -e "$FAKE/front_isole" ] ;;
  *) exit 1 ;;
esac
'''


class EssaiReseau(unittest.TestCase):
    def run_check(self, *failures):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        fake = Path(directory.name)
        (fake / "kubectl").write_text(FAKE_KUBECTL)
        (fake / "kubectl").chmod(0o755)
        for name in failures:
            (fake / name).touch()
        env = {**os.environ, "PATH": f"{fake}{os.pathsep}{os.environ['PATH']}", "FAKE": str(fake)}
        return subprocess.run([str(SCRIPT), "microcrm-staging"], env=env, capture_output=True, text=True, timeout=30)

    def test_regle_appliquee(self):
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_chaque_panne_fait_echouer_avec_sa_raison(self):
        for failure, reason in (
            ("sans_regle", "NetworkPolicy"),
            ("base_arretee", "le back ne joint pas la base"),
            ("base_tombe", "tombée pendant l'essai"),
            ("sans_dns", "pas résolu"),
            ("front_isole", "le front ne joint pas le back"),
        ):
            with self.subTest(failure=failure):
                result = self.run_check(failure)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn(reason, result.stderr)


if __name__ == "__main__":
    unittest.main()
