"""Garde-fous de scripts/aws/production_aws.sh (production AWS éphémère), sans compte AWS : le script est sourcé et ses
accès (aws, GitHub, SSM, Terraform) sont remplacés par des fonctions qui notent leurs appels."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "aws" / "production_aws.sh"

# Par défaut : une machine en marche, une session ouverte jusqu'en 2286, pas d'ELK.
FAKES = """
credentials() { :; }
check_tools() { :; }
INSTANCE=i-exemple DEADLINE=9999999999 ELK=""
aws() { echo "aws $*"; }
instance() { echo "$INSTANCE"; }
deadline() { echo "$DEADLINE"; }
elk_attached() { [[ -n "$ELK" ]]; }
write_deadline() { echo "ECHEANCE $1"; }
clear_deadline() { echo "ECHEANCE effacee"; }
remote() { echo "SSM $1"; }
tf_init() { :; }
tf_logged() { echo "TERRAFORM $*"; INSTANCE=""; }
nothing_left() { echo "CONTROLE"; }
configure() { echo "ANSIBLE $*"; }
wait_for_instance() { :; }
check_images() { :; }
open_tunnel() { :; }
close_tunnel() { :; }
smoke() { echo "SANTE"; }
digests() { echo "sha256:front sha256:back"; }
github() { echo "$STAGING"; }
STAGING=success
"""


class ProductionAwsTest(unittest.TestCase):
    def run_code(self, code, **environment):
        env = {key: value for key, value in os.environ.items() if key != "GITHUB_ACTIONS"}
        env.update(environment)
        return subprocess.run(["bash", "-c", f'. "{SCRIPT}"\n{FAKES}\n{code}'], env=env, capture_output=True,
                              text=True, check=False, timeout=30)

    def assert_ok(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_commande_inconnue(self):
        result = subprocess.run(["bash", str(SCRIPT), "supprimer"], capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 2)
        self.assertIn("Usage", result.stderr)

    def test_la_sortie_de_terraform_est_gardee(self):
        with tempfile.TemporaryDirectory() as folder:
            result = self.run_code(f'root="{folder}"; open_detail stop; echo trace >>"$detail"; cat "$detail"')
        self.assert_ok(result)
        self.assertEqual(result.stdout.strip(), "trace")

    def test_la_pile_visee_est_la_production(self):
        result = self.run_code('echo "$name $port $tf_dir"')
        self.assertIn("microcrm 4443 ", result.stdout)
        self.assertTrue(result.stdout.strip().endswith("deploy/terraform/aws-production"), result.stdout)

    def test_arret_sauvegarde_avant_de_detruire(self):
        result = self.run_code("cmd_stop")
        self.assert_ok(result)
        out = result.stdout
        self.assertLess(out.index("SSM microcrm save-session"), out.index("TERRAFORM destroy"))
        self.assertLess(out.index("TERRAFORM destroy"), out.index("ECHEANCE effacee"))

    def test_sauvegarde_en_echec_ne_detruit_rien(self):
        result = self.run_code("remote() { fail 'pg_dump'; }; cmd_stop")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("TERRAFORM", result.stdout)

    def test_elk_rattache_refuse_avant_toute_action(self):
        result = self.run_code("ELK=1; cmd_stop")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("elk_aws.sh destroy production", result.stdout + result.stderr)
        self.assertNotIn("SSM", result.stdout)
        self.assertNotIn("TERRAFORM", result.stdout)

    def test_session_jamais_ouverte_n_ecrase_pas_la_derniere_copie(self):
        result = self.run_code("DEADLINE=; cmd_stop")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("--sans-sauvegarde", result.stderr)
        self.assertNotIn("SSM", result.stdout)
        self.assertNotIn("TERRAFORM", result.stdout)

    def test_sans_sauvegarde_detruit_sans_toucher_aux_copies(self):
        result = self.run_code("DEADLINE=; cmd_stop --sans-sauvegarde")
        self.assert_ok(result)
        self.assertNotIn("SSM", result.stdout)
        self.assertIn("TERRAFORM destroy", result.stdout)

    def test_echeance_future_ne_fait_rien(self):
        result = self.run_code("cmd_expire")
        self.assert_ok(result)
        self.assertNotIn("TERRAFORM", result.stdout)

    def test_echeance_passee_arrete(self):
        result = self.run_code("DEADLINE=1000; cmd_expire")
        self.assert_ok(result)
        self.assertIn("SSM microcrm save-session", result.stdout)
        self.assertIn("TERRAFORM destroy", result.stdout)

    def test_machine_sans_echeance_lisible_alerte_sans_detruire(self):
        for deadline in ("", "demain"):
            with self.subTest(deadline=deadline):
                result = self.run_code(f"DEADLINE={deadline}; cmd_expire")
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("TERRAFORM", result.stdout)

    def test_sans_machine_expire_ne_fait_rien(self):
        result = self.run_code("INSTANCE=; cmd_expire")
        self.assert_ok(result)
        self.assertNotIn("TERRAFORM", result.stdout)

    def test_nouvelle_session_installe_puis_restaure_puis_fixe_l_echeance(self):
        result = self.run_code("INSTANCE=; DEADLINE=; cmd_start v1.2.3")
        self.assert_ok(result)
        out = result.stdout
        order = [out.index(step) for step in ("TERRAFORM apply", "ANSIBLE sha256:front sha256:back",
                                              "SSM microcrm restore-session", "SANTE", "ECHEANCE ")]
        self.assertEqual(order, sorted(order), out)

    def test_release_pendant_une_session_met_a_niveau_sans_restaurer(self):
        result = self.run_code("cmd_start v1.2.3")
        self.assert_ok(result)
        self.assertIn("SSM microcrm deploy sha256:front sha256:back", result.stdout)
        self.assertNotIn("restore", result.stdout)
        self.assertNotIn("TERRAFORM", result.stdout)

    def test_version_non_validee_par_le_staging_aws_est_refusee(self):
        result = self.run_code("INSTANCE=; STAGING=; cmd_start v1.2.3")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("staging-aws", result.stderr)
        self.assertNotIn("TERRAFORM", result.stdout)

    def test_le_controle_du_staging_peut_etre_leve_depuis_un_poste(self):
        result = self.run_code("INSTANCE=; DEADLINE=; STAGING=; cmd_start v1.2.3", SKIP_STAGING_CHECK="1")
        self.assert_ok(result)

    def test_abandon_detruit_une_ouverture_ratee_seulement(self):
        result = self.run_code("DEADLINE=; cmd_abandon")
        self.assert_ok(result)
        self.assertIn("TERRAFORM destroy", result.stdout)
        result = self.run_code("cmd_abandon")
        self.assert_ok(result)
        self.assertNotIn("TERRAFORM", result.stdout)

    def test_version_mal_formee_refusee(self):
        result = self.run_code("cmd_start 'v1;rm'")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("SSM", result.stdout)

    def test_duree_par_defaut_et_parametrable(self):
        for hours, expected in ((None, 24), ("3", 3)):
            with self.subTest(hours=hours):
                environment = {} if hours is None else {"PRODUCTION_DUREE_HEURES": hours}
                result = self.run_code('date() { echo 1000; }; new_deadline', **environment)
                self.assertEqual(result.stdout.strip(), str(1000 + expected * 3600), result.stderr)

    def test_duree_invalide_refusee(self):
        for hours in ("0", "-1", "abc", "1000"):
            with self.subTest(hours=hours):
                result = self.run_code("cmd_extend " + hours)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("ECHEANCE ", result.stdout)


if __name__ == "__main__":
    unittest.main()
