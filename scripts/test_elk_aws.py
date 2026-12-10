"""ELK sur AWS (scripts/aws/elk_aws.sh), sans compte AWS : `terraform`, `ansible-playbook` et `aws` sont des programmes
factices qui notent ce qu'ils reçoivent."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "aws" / "elk_aws.sh"
LOG = '#!/bin/sh\necho "{name} $*" >>"$SEEN/appels"\n'
TERRAFORM = LOG.format(name="terraform") + 'exit "${TERRAFORM_STATUS:-0}"\n'
ANSIBLE = LOG.format(name="ansible-playbook") + 'echo "cles=${AWS_ACCESS_KEY_ID:-aucune}" >>"$SEEN/appels"\n'
# `configure export-credentials` rend des identifiants ; les contrôles de restes rendent LEFT (vide : rien).
AWS = LOG.format(name="aws") + '''case "$*" in
  "configure export-credentials"*) echo "export AWS_ACCESS_KEY_ID=temporaire" ;;
  "sts get-caller-identity"*) printf 000000000000 ;;
  *describe-instances*|*describe-volumes*|*describe-security-groups*) printf "%s" "$LEFT" ;;
  *get-role*|*head-bucket*) [ -n "$LEFT" ] || exit 255 ;;
esac
'''


class ElkAws(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        folder = Path(self.folder.name)
        for name, content in (("terraform", TERRAFORM), ("ansible-playbook", ANSIBLE), ("aws", AWS),
                              ("session-manager-plugin", "#!/bin/sh\n")):
            (folder / name).write_text(content)
            (folder / name).chmod(0o755)

    def run_script(self, *arguments, **environment):
        folder = self.folder.name
        env = {key: value for key, value in os.environ.items() if not key.startswith("AWS_") and key != "GITHUB_ACTIONS"}
        env.update({"PATH": f"{folder}:{os.environ['PATH']}", "SEEN": folder, "ANSIBLE_VENV": f"{folder}/pas-de-venv",
                    "LEFT": ""}, **environment)
        if len(arguments) == 1 and arguments[0] != "supprimer":
            arguments = (*arguments, "staging")
        return subprocess.run(["bash", str(SCRIPT), *arguments], env=env, capture_output=True, text=True, timeout=30,
                              check=False)

    def calls(self):
        log = Path(self.folder.name) / "appels"
        return log.read_text().splitlines() if log.exists() else []

    def position(self, fragment):
        return next(i for i, line in enumerate(self.calls()) if fragment in line)

    def test_commande_inconnue(self):
        result = self.run_script("supprimer")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_l_environnement_est_obligatoire(self):
        for arguments in (("destroy", ""), ("create", "essai")):
            with self.subTest(arguments=arguments):
                result = self.run_script(*arguments)
                self.assertEqual(result.returncode, 2)
                self.assertEqual(self.calls(), [])

    def test_chaque_environnement_a_son_etat_et_son_nom(self):
        result = self.run_script("create", "production")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        apply = self.calls()[self.position(" apply ")]
        self.assertIn("environment=production", apply)
        self.assertIn("/production.tfstate", apply)
        self.assertIn("elk_aws_environment=production", self.calls()[self.position("ansible-playbook")])

    def test_create_cree_par_terraform_puis_configure_par_ansible(self):
        result = self.run_script("create")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertLess(self.position("apply"), self.position("elk_installer.yml"))

    def test_ansible_ne_recoit_pas_les_identifiants_de_15_minutes(self):
        # L'installation d'ELK peut durer plus que ces identifiants : Ansible lit la session, qui se renouvelle.
        result = self.run_script("create")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("cles=aucune", self.calls())

    def test_un_echec_de_terraform_arrete_avant_ansible(self):
        result = self.run_script("create", TERRAFORM_STATUS="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(any("ansible-playbook" in line for line in self.calls()))

    def test_destroy_detruit_puis_controle_qu_il_ne_reste_rien(self):
        result = self.run_script("destroy")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertLess(self.position("destroy"), self.position("describe-instances"))
        self.assertIn("plus aucune ressource", result.stdout)

    def test_destroy_signale_les_restes(self):
        result = self.run_script("destroy", LEFT="reste-1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("reste-1", result.stderr)

    def test_verify_et_report_lancent_leur_playbook(self):
        for command, playbook in (("verify", "elk_verifier.yml"), ("report", "elk_rapport.yml")):
            with self.subTest(command=command):
                result = self.run_script(command)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertTrue(any("ansible-playbook" in line and playbook in line for line in self.calls()))


if __name__ == "__main__":
    unittest.main()
