"""Le numéro de compte AWS ne sort ni par le journal d'un workflow ni par ses artefacts (dépôt public)."""

import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / ".github" / "workflows"
SCRIPT = ROOT / "scripts" / "aws" / "masquer_compte.sh"
COMPTE = "123456789012"


def masquer(folder, arn=f"arn:aws:iam::{COMPTE}:role/essai"):
    return subprocess.run([str(SCRIPT), str(folder)], env={**os.environ, "AWS_ROLE_ARN": arn},
                          capture_output=True, text=True, check=False)


class CompteAwsTest(unittest.TestCase):
    def test_chaque_connexion_a_aws_masque_le_numero_dans_le_journal(self):
        connexions = 0
        for workflow in sorted(WORKFLOWS.glob("*.yml")):
            for etape in re.split(r"\n      - ", workflow.read_text()):
                if "uses: aws-actions/configure-aws-credentials@" in etape:
                    connexions += 1
                    with self.subTest(workflow=workflow.name):
                        self.assertRegex(etape, r"\n\s+mask-aws-account-id: true\b")
        self.assertGreaterEqual(connexions, 3)

    def test_le_numero_disparait_des_fichiers_y_compris_des_sous_dossiers(self):
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "sous").mkdir()
            journal = Path(folder) / "sous" / "all.terraform.log"
            journal.write_text(f"arn:aws:iam::{COMPTE}:role/a\nmicrocrm-sauvegardes-{COMPTE}-eu-north-1\nautre 42\n")
            resultat = masquer(folder)
            self.assertEqual(resultat.returncode, 0, resultat.stderr)
            self.assertEqual(journal.read_text(),
                             "arn:aws:iam::<compte>:role/a\nmicrocrm-sauvegardes-<compte>-eu-north-1\nautre 42\n")

    def test_un_dossier_absent_n_est_pas_une_erreur(self):
        self.assertEqual(masquer("/nulle/part").returncode, 0)

    def test_sans_numero_lisible_le_script_echoue(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertNotEqual(masquer(folder, arn="").returncode, 0)

    def test_les_journaux_ne_sont_publies_qu_apres_masquage(self):
        for workflow in sorted(WORKFLOWS.glob("*aws*.yml")) + [WORKFLOWS / "promote.yml"]:
            texte = workflow.read_text()
            if "actions/upload-artifact@" not in texte:
                continue
            with self.subTest(workflow=workflow.name):
                self.assertLess(texte.index("scripts/aws/masquer_compte.sh"), texte.index("actions/upload-artifact@"))
                self.assertIn("if: always() && steps.masquage.outcome == 'success'", texte)


if __name__ == "__main__":
    unittest.main()
