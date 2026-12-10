"""Garde-fous des workflows de la production AWS (promote.yml, production-aws-stop.yml), lus comme du texte."""

import re
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parent.parent / ".github" / "workflows"


def code(name):
    """Texte d'un workflow sans ses commentaires."""
    return "\n".join(line for line in (WORKFLOWS / name).read_text().splitlines() if not line.lstrip().startswith("#"))


class ProductionWorkflowsTest(unittest.TestCase):
    def test_les_deux_workflows_ne_tournent_jamais_ensemble(self):
        for name in ("promote.yml", "production-aws-stop.yml"):
            with self.subTest(workflow=name):
                self.assertRegex(code(name), r"concurrency:\n  group: production\n  cancel-in-progress: false")

    def test_seulement_une_fois_la_production_aws_installee(self):
        for name in ("promote.yml", "production-aws-stop.yml"):
            with self.subTest(workflow=name):
                self.assertIn("vars.PRODUCTION_AWS == 'true'", code(name))
                self.assertIn("environment: production-aws", code(name))
                self.assertIn("id-token: write", code(name))

    def test_la_release_ouvre_une_session_et_abandonne_une_ouverture_ratee(self):
        text = code("promote.yml")
        self.assertIn("types: [released]", text)
        self.assertIn('scripts/aws/production_aws.sh start "$TAG"', text)
        self.assertRegex(text, r"if: \(failure\(\) \|\| cancelled\(\)\).*\n\s*run: .*production_aws\.sh abandon")
        self.assertNotIn("SKIP_STAGING_CHECK", text)

    def test_l_echeance_est_controlee_toutes_les_heures_et_la_fin_peut_etre_demandee(self):
        text = code("production-aws-stop.yml")
        self.assertRegex(text, r"cron: '\d{1,2} \* \* \* \*'")
        self.assertIn("workflow_dispatch:", text)
        self.assertIn("scripts/aws/production_aws.sh", text)
        # Un lancement planifié n'a pas de saisie : il ne doit qu'appliquer l'échéance.
        self.assertIn("ACTION: ${{ inputs.action || 'expire' }}", text)

    def test_aucune_saisie_n_est_inseree_dans_une_commande(self):
        for name in ("promote.yml", "production-aws-stop.yml"):
            with self.subTest(workflow=name):
                commands = re.findall(r"run: \|?(.*(?:\n          .*)*)", code(name))
                self.assertTrue(commands)
                for command in commands:
                    self.assertNotIn("${{ inputs", command)
                    self.assertNotIn("${{ github.event", command)


if __name__ == "__main__":
    unittest.main()
