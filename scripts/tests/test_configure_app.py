"""Configuration de la machine de l'application par Ansible (scripts/aws/configure_app.sh), sans compte AWS ni Ansible :
`terraform` et `ansible-playbook` sont remplacés par des programmes factices qui notent ce qu'ils reçoivent."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "aws" / "configure_app.sh"
FRONT = "sha256:" + "a" * 64
BACK = "sha256:" + "b" * 64
TERRAFORM = """#!/bin/sh
echo "$@" >>"$SEEN/appels-terraform"
case "$*" in
  *instance_id) printf i-0123456789abcdef0 ;;
  *backup_bucket) printf exemple-sauvegardes ;;
  *transfer_bucket) printf exemple-ansible ;;
  *region) printf eu-north-1 ;;
  *url) printf https://localhost:4444 ;;
  *alert_topic) [ -n "$TOPIC" ] || exit 1; printf "$TOPIC" ;;
  *) exit 1 ;;
esac
"""
ANSIBLE = """#!/bin/sh
echo "$@" >"$SEEN/arguments"
while [ $# -gt 0 ]; do
  if [ "$1" = -i ]; then cp "$2" "$SEEN/inventaire"; echo "$2" >"$SEEN/chemin"; fi
  shift
done
exit "${ANSIBLE_STATUS:-0}"
"""


class ConfigureApp(unittest.TestCase):
    def run_script(self, *arguments, **environment):
        folder = Path(self.folder.name)
        for name, content in (("terraform", TERRAFORM), ("ansible-playbook", ANSIBLE)):
            (folder / name).write_text(content)
            (folder / name).chmod(0o755)
        env = {**os.environ, "PATH": f"{folder}:{os.environ['PATH']}", "SEEN": str(folder),
               "ANSIBLE_VENV": str(folder / "pas-de-venv"), "IMAGE_PREFIX": "ghcr.io/exemple/depot/", **environment}
        return subprocess.run(["bash", str(SCRIPT), *arguments], env=env, capture_output=True, text=True, timeout=30,
                              check=False)

    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)

    def seen(self, name):
        return (Path(self.folder.name) / name).read_text()

    def test_vise_l_instance_de_l_etat_par_session_manager(self):
        result = self.run_script(FRONT, BACK)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        inventory = self.seen("inventaire")
        self.assertIn("[orion]\ni-0123456789abcdef0\n", inventory)
        self.assertIn("ansible_connection=community.aws.aws_ssm", inventory)
        self.assertIn("ansible_aws_ssm_bucket_name=exemple-ansible", inventory)
        self.assertIn("ansible_aws_ssm_region=eu-north-1", inventory)
        self.assertNotIn("localhost ansible_connection=local", inventory)

    def test_donne_la_version_le_seau_et_l_adresse_au_playbook(self):
        result = self.run_script(FRONT, BACK)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        arguments = self.seen("arguments")
        for expected in ("application.yml", f"microcrm_front_digest={FRONT}", f"microcrm_back_digest={BACK}",
                         "microcrm_image_prefix=ghcr.io/exemple/depot/", "microcrm_bucket=exemple-sauvegardes",
                         "microcrm_public_url=https://localhost:4444"):
            self.assertIn(expected, arguments)

    def test_un_etat_distant_est_lu_dans_son_dossier_sans_fichier_d_etat(self):
        result = self.run_script(FRONT, BACK, TF_DIR="/exemple/aws-production", TOPIC="sujet-exemple")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("-chdir=/exemple/aws-production output -raw instance_id", self.seen("appels-terraform"))
        self.assertNotIn("-state=", self.seen("appels-terraform"))
        self.assertIn("microcrm_alert_topic=sujet-exemple", self.seen("arguments"))

    def test_une_etiquette_est_refusee_avant_tout(self):
        result = self.run_script(FRONT, "latest")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((Path(self.folder.name) / "arguments").exists())

    def test_l_echec_d_ansible_est_rendu_et_l_inventaire_supprime(self):
        result = self.run_script(FRONT, BACK, ANSIBLE_STATUS="4")
        self.assertEqual(result.returncode, 4)
        self.assertFalse(Path(self.seen("chemin").strip()).exists())


if __name__ == "__main__":
    unittest.main()
