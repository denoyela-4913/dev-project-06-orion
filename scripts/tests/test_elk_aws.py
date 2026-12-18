"""ELK sur AWS (scripts/aws/elk_aws.sh), sans compte AWS : `terraform`, `ansible-playbook` et `aws` sont des programmes
factices qui notent ce qu'ils reçoivent."""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "aws" / "elk_aws.sh"
LOG = '#!/bin/sh\necho "{name} $*" >>"$SEEN/appels"\n'
TERRAFORM = LOG.format(name="terraform") + 'exit "${TERRAFORM_STATUS:-0}"\n'
ANSIBLE = LOG.format(name="ansible-playbook") + 'echo "cles=${AWS_ACCESS_KEY_ID:-aucune}" >>"$SEEN/appels"\n'
# `configure export-credentials` rend des identifiants ; les contrôles de restes rendent LEFT (vide : rien).
AWS = LOG.format(name="aws") + '''case "$*" in
  "configure export-credentials"*) echo "export AWS_ACCESS_KEY_ID=temporaire" ;;
  "sts get-caller-identity"*) printf 000000000000 ;;
  "eks list-clusters"*) printf "%s" "$CLUSTER" ;;
  *"Values=running --query"*) printf "%s" "${INSTANCE-i-factice}" ;;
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
        # Copie du script : il cherche l'état Terraform à côté de lui, et le test en écrit un faux.
        for sub_folder in ("scripts/aws", "scripts/lib", "deploy/terraform/elk", "deploy/ansible"):
            (folder / "depot" / sub_folder).mkdir(parents=True)
        for name in ("elk_aws.sh", "env_credentials.sh"):
            shutil.copy(SCRIPT.parent / name, folder / "depot" / "scripts" / "aws" / name)
        shutil.copy(SCRIPT.parent.parent / "lib" / "lib_aws.sh", folder / "depot" / "scripts" / "lib" / "lib_aws.sh")
        self.script = folder / "depot" / "scripts" / "aws" / "elk_aws.sh"

    def attach(self, environment="staging"):
        state = self.script.parents[2] / "deploy" / "terraform" / "elk" / f"{environment}.tfstate"
        state.write_text('{"resources": [{"type": "aws_vpc_security_group_egress_rule", "name": "app_to_elk"}]}')

    def run_script(self, *arguments, **environment):
        folder = self.folder.name
        env = {key: value for key, value in os.environ.items() if not key.startswith("AWS_") and key != "GITHUB_ACTIONS"}
        env.update({"PATH": f"{folder}:{os.environ['PATH']}", "SEEN": folder, "ANSIBLE_VENV": f"{folder}/pas-de-venv",
                    "LEFT": "", "CLUSTER": ""}, **environment)
        if len(arguments) == 1 and arguments[0] != "supprimer":
            arguments = (*arguments, "staging")
        return subprocess.run(["bash", str(self.script), *arguments], env=env, capture_output=True, text=True, timeout=30,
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

    def test_sans_option_elk_reste_isole(self):
        result = self.run_script("create")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("app_name", " ".join(self.calls()))
        self.assertNotIn("elk_logstash_bind", " ".join(self.calls()))

    def test_application_place_elk_dans_le_reseau_de_l_environnement(self):
        for environment, application in (("staging", "microcrm-staging"), ("production", "microcrm")):
            with self.subTest(environment=environment):
                result = self.run_script("create", environment, "--application")
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                apply = [line for line in self.calls() if " apply " in line][-1]
                self.assertIn(f"app_name={application} ", apply + " ")
                installer = [line for line in self.calls() if "elk_installer.yml" in line][-1]
                self.assertIn("elk_logstash_bind=0.0.0.0", installer)

    def test_l_option_n_est_pas_acceptee_ailleurs(self):
        for arguments in (("destroy", "staging", "--application"), ("create", "staging", "--autre")):
            with self.subTest(arguments=arguments):
                self.assertEqual(self.run_script(*arguments).returncode, 2)
                self.assertEqual(self.calls(), [])

    def test_un_elk_rattache_le_reste(self):
        # Sans cela, un « create » sans l'option déplacerait la machine et perdrait ses données.
        self.attach()
        for command in ("create", "plan", "destroy"):
            with self.subTest(command=command):
                result = self.run_script(command)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                terraform = [line for line in self.calls() if line.startswith("terraform") and "init" not in line][-1]
                self.assertIn("app_name=microcrm-staging", terraform)

    def test_connect_exige_un_elk_rattache(self):
        result = self.run_script("connect")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("--application", result.stderr)
        self.assertEqual(self.calls(), [])

    def test_connect_lance_la_collecte(self):
        self.attach()
        result = self.run_script("connect", APP_STACK="autre-nom")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        call = self.calls()[self.position("journaux.yml")]
        self.assertIn("elk_journaux_application=autre-nom", call)

    def test_une_application_sur_eks_est_reconnue_a_son_cluster(self):
        result = self.run_script("create", "staging", "--application", CLUSTER="microcrm-eks-staging")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("app_name=microcrm-eks-staging-eks ", self.calls()[self.position(" apply ")] + " ")

    def test_le_nom_donne_l_emporte_sur_le_cluster(self):
        self.attach()
        result = self.run_script("connect", APP_STACK="autre-nom", CLUSTER="microcrm-eks-staging")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("elk_journaux_application=autre-nom", self.calls()[self.position("journaux.yml")])

    def test_connect_vers_eks_passe_par_le_cluster(self):
        self.attach()
        result = self.run_script("connect", CLUSTER="microcrm-eks-staging")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertLess(self.position("update-kubeconfig --region eu-north-1 --name microcrm-eks-staging "),
                        self.position("journaux_eks.yml"))
        self.assertFalse(any("journaux.yml" in line for line in self.calls()))

    def test_destroy_garde_le_reseau_d_eks_meme_sans_cluster(self):
        state = self.script.parents[2] / "deploy" / "terraform" / "elk" / "staging.tfstate"
        state.write_text('{"app_to_elk": "app_to_elk", "values": ["microcrm-eks-staging-eks"]}')
        result = self.run_script("destroy")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("app_name=microcrm-eks-staging-eks ", self.calls()[self.position(" destroy ")] + " ")

    def test_kibana_ouvre_un_tunnel_vers_l_instance(self):
        result = self.run_script("kibana")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        call = self.calls()[self.position("start-session")]
        self.assertIn("--target i-factice", call)
        self.assertIn("5601", call)
        self.assertIn("microcrm_viewer", result.stdout)

    def test_kibana_sans_machine(self):
        result = self.run_script("kibana", INSTANCE="")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(any("start-session" in line for line in self.calls()))


    def archive(self):
        folder = Path(self.folder.name) / "une-archive"
        folder.mkdir()
        (folder / "manifest.json").write_text("{}")
        return folder

    def test_export_ecrit_hors_du_depot_par_environnement(self):
        result = self.run_script("export", "production")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        call = self.calls()[self.position("elk_exporter.yml")]
        self.assertIn(f"{self.folder.name}/elk-archives/production/", call)

    def test_import_envoie_le_dossier_donne(self):
        folder = self.archive()
        result = self.run_script("import", "production", str(folder))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        call = self.calls()[self.position("elk_importer.yml")]
        self.assertIn(f"elk_archive_dir='{folder}'", call)

    def test_import_exige_une_archive(self):
        for arguments in (("import", "staging"), ("import", "staging", self.folder.name)):
            with self.subTest(arguments=arguments):
                self.assertNotEqual(self.run_script(*arguments).returncode, 0)
                self.assertEqual(self.calls(), [])


if __name__ == "__main__":
    unittest.main()
