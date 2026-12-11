"""Garde-fous des workflows de la production AWS (promote.yml, production-aws-stop.yml), lus comme du texte."""

import re
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parents[2] / ".github" / "workflows"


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
        self.assertIn('"$PRODUCTION_SCRIPT" start "$TAG"', text)
        self.assertRegex(text, r"if: \(failure\(\) \|\| cancelled\(\)\).*\n\s*run: '\"\$PRODUCTION_SCRIPT\" abandon'")
        self.assertNotIn("SKIP_STAGING_CHECK", text)

    def test_l_echeance_est_controlee_toutes_les_heures_et_la_fin_peut_etre_demandee(self):
        text = code("production-aws-stop.yml")
        self.assertRegex(text, r"cron: '\d{1,2} \* \* \* \*'")
        self.assertIn("workflow_dispatch:", text)
        self.assertIn('"$PRODUCTION_SCRIPT" "$ACTION"', text)
        # Un lancement planifié n'a pas de saisie : il ne doit qu'appliquer l'échéance.
        self.assertIn("ACTION: ${{ inputs.action || 'expire' }}", text)

    def test_eks_seulement_sur_demande_ec2_sinon(self):
        # La bascule est un réglage du dépôt, pas une fusion : sans lui, la production reste l'instance EC2.
        choix = ("PRODUCTION_SCRIPT: ${{ vars.PRODUCTION_CIBLE == 'eks' && 'scripts/aws/eks_aws.sh' "
                 "|| 'scripts/aws/production_aws.sh' }}")
        for name in ("promote.yml", "production-aws-stop.yml"):
            with self.subTest(workflow=name):
                text = code(name)
                self.assertIn(choix, text)
                self.assertIn("EKS_ADMIN_ARN: ${{ secrets.EKS_ADMIN_ARN }}", text)
                self.assertRegex(text, r"uses: azure/setup-helm@[0-9a-f]{40}")
                self.assertNotRegex(text, r"run: .*(production|eks)_aws\.sh")

    def test_la_creation_d_un_cluster_a_le_temps_d_aboutir(self):
        self.assertIn("timeout-minutes: 60", code("promote.yml"))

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
