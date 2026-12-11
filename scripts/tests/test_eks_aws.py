"""Garde-fous de scripts/aws/eks_aws.sh (production sur EKS), sans compte AWS ni cluster : le script est sourcé et ses
accès (aws, GitHub, Terraform, kubectl, scripts de déploiement) sont remplacés par des fonctions qui notent leurs appels."""

import os
import subprocess
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "aws" / "eks_aws.sh"

# Par défaut : un cluster en marche, une session ouverte jusqu'en 2286, ni machine EC2 ni ELK ni volume restant.
FAKES = """
credentials() { :; }
check_tools() { :; }
CLUSTER=microcrm DEADLINE=9999999999 ELK="" EC2="" VOLUMES="" STAGING=success
aws_names() { backup_bucket=sauvegardes; state_bucket=etat; }
cluster() { echo "$CLUSTER"; }
deadline() { echo "$DEADLINE"; }
write_deadline() { echo "ECHEANCE $session_prefix"; }
clear_deadline() { echo "ECHEANCE effacee"; }
elk_attached() { [[ -n "$ELK" ]]; }
ec2_production() { echo "$EC2"; }
leftover_volumes() { echo "$VOLUMES"; }
github() { echo "$STAGING"; }
digests() { echo "sha256:front sha256:back"; }
connect() { echo "KUBECONFIG"; }
tf_stack() { echo "TERRAFORM $1 $2"; [[ "$1 $2" == "cluster destroy" ]] && CLUSTER=""; return 0; }
state_resources() { :; }
db_backup() { echo "BACKUP" >&2; echo donnees >"$1/microcrm-production.dump"; }
db_restore() { echo "RESTORE"; }
s3_copy() { echo "S3 $1 $2"; [[ "$2" != s3://* ]] && cp "$SOURCE" "$2"; [[ "$1" != s3://* ]] && cp "$1" "$SOURCE"; return 0; }
s3_keys() { echo "$KEYS"; }
upgrade_app() { echo "DEPLOY $*"; }
verify_app() { echo "SANTE"; }
repository_name() { echo "Proprietaire/Depot"; }
KEYS="sessions/derniere.dump"
SOURCE=$(mktemp)
"""


class EksAwsTest(unittest.TestCase):
    def run_code(self, code, **environment):
        env = {key: value for key, value in os.environ.items() if key not in ("GITHUB_ACTIONS", "EKS_ENV")}
        env.update(environment)
        return subprocess.run(["bash", "-c", f'. "{SCRIPT}"\n{FAKES}\n{code}'], env=env, capture_output=True,
                              text=True, check=False, timeout=30)

    def assert_ok(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def assert_order(self, output, *steps):
        positions = [output.index(step) for step in steps]
        self.assertEqual(positions, sorted(positions), output)

    def assert_refused(self, result, *absent):
        self.assertNotEqual(result.returncode, 0, result.stdout)
        for word in absent:
            self.assertNotIn(word, result.stdout)

    def credentials(self, **environment):
        """La vraie fonction `credentials`, deux fois de suite comme dans une session, puis ce que Terraform verrait."""
        env = {key: value for key, value in os.environ.items() if not key.startswith("AWS_") and key != "GITHUB_ACTIONS"}
        code = (f'. "{SCRIPT}"\naws() {{ :; }}\ncredentials; credentials\n'
                'echo "profil=${AWS_PROFILE:-} cle=${AWS_ACCESS_KEY_ID:-}"; cat "${AWS_CONFIG_FILE:-/dev/null}"')
        result = subprocess.run(["bash", "-c", code], env={**env, **environment}, capture_output=True, text=True,
                                check=False, timeout=30)
        self.assert_ok(result)
        return result.stdout

    def test_hors_ci_les_identifiants_se_renouvellent_pendant_les_longues_operations(self):
        # Ceux d'`aws login` durent 15 minutes, moins que la création d'un cluster (essai du 11/12/2026).
        output = self.credentials(AWS_PROFILE="essai", AWS_CONFIG_FILE="/chemin/config", AWS_ACCESS_KEY_ID="perimee")
        self.assertIn("profil=orion-session cle=\n", output)
        self.assertIn('credential_process = env AWS_CONFIG_FILE="/chemin/config" aws configure export-credentials '
                      "--profile essai --format process", output)

    def bucket_names(self, environment):
        code = f'. "{SCRIPT}"\naws() {{ echo 000000000000; }}\naws_names; echo "$backup_bucket $state_bucket"'
        env = {key: value for key, value in os.environ.items() if key not in ("GITHUB_ACTIONS", "EKS_ENV")}
        result = subprocess.run(["bash", "-c", code], env={**env, "EKS_ENV": environment}, capture_output=True,
                                text=True, check=False, timeout=30)
        self.assert_ok(result)
        return result.stdout.split()

    def test_le_staging_eks_n_a_pas_les_seaux_du_staging_ec2(self):
        # La répétition staging-aws (EC2) crée et VIDE « microcrm-staging-sauvegardes-… » : le staging EKS y perdrait ses
        # sauvegardes, et sa création échouerait (essai du 11/12/2026).
        self.assertEqual(self.bucket_names("staging"), ["microcrm-eks-staging-sauvegardes-000000000000-eu-north-1",
                                                       "microcrm-eks-staging-etat-000000000000-eu-north-1"])

    def test_la_production_garde_ses_seaux_permanents(self):
        self.assertEqual(self.bucket_names("production"), ["microcrm-sauvegardes-000000000000-eu-north-1",
                                                          "microcrm-etat-000000000000-eu-north-1"])

    def test_dans_la_ci_les_identifiants_du_workflow_sont_gardes(self):
        output = self.credentials(GITHUB_ACTIONS="true", AWS_ACCESS_KEY_ID="ci")
        self.assertIn("profil= cle=ci\n", output)

    def test_premiere_ouverture_cluster_application_restauration_puis_echeance(self):
        result = self.run_code("CLUSTER=; DEADLINE=; cmd_start v1.2.3")
        self.assert_ok(result)
        self.assert_order(result.stdout, "TERRAFORM cluster apply", "TERRAFORM app apply", "RESTORE", "SANTE",
                          "ECHEANCE sessions")
        self.assertNotIn("DEPLOY", result.stdout)

    def test_session_ouverte_sauvegarde_puis_met_a_niveau_sans_terraform(self):
        result = self.run_code("cmd_start v1.2.3")
        self.assert_ok(result)
        self.assert_order(result.stdout, "s3://sauvegardes/sessions/derniere.dump", "DEPLOY 1.2.3 sha256:front sha256:back")
        self.assertNotIn("TERRAFORM", result.stdout)
        self.assertNotIn("RESTORE", result.stdout)

    def test_production_ec2_allumee_refuse_l_ouverture(self):
        result = self.run_code("CLUSTER=; DEADLINE=; EC2=i-exemple; cmd_start v1.2.3")
        self.assert_refused(result, "TERRAFORM", "ECHEANCE")
        self.assertIn("production_aws.sh stop", result.stdout + result.stderr)

    def test_version_non_validee_par_le_staging_est_refusee(self):
        result = self.run_code("CLUSTER=; STAGING=; cmd_start v1.2.3")
        self.assert_refused(result, "TERRAFORM")

    def test_seau_avec_sauvegardes_mais_sans_copie_de_session_refuse(self):
        result = self.run_code("CLUSTER=; DEADLINE=; KEYS=microcrm-20261201T000000Z.dump; cmd_start v1.2.3")
        self.assert_refused(result, "RESTORE", "ECHEANCE")

    def test_seau_vide_part_de_zero(self):
        result = self.run_code("CLUSTER=; DEADLINE=; KEYS=; cmd_start v1.2.3")
        self.assert_ok(result)
        self.assertNotIn("RESTORE", result.stdout)

    def test_arret_sauvegarde_puis_application_puis_cluster(self):
        result = self.run_code("cmd_stop")
        self.assert_ok(result)
        self.assert_order(result.stdout, "s3://sauvegardes/sessions/derniere.dump", "TERRAFORM app destroy",
                          "TERRAFORM cluster destroy", "ECHEANCE effacee")

    def test_sauvegarde_en_echec_ne_detruit_rien(self):
        result = self.run_code("db_backup() { return 1; }; cmd_stop")
        self.assert_refused(result, "TERRAFORM", "ECHEANCE")

    def test_sauvegarde_sans_fichier_ne_detruit_rien(self):
        # backup.sh réussit sans rien écrire quand il ne trouve ni base ni volume.
        result = self.run_code("db_backup() { :; }; cmd_stop")
        self.assert_refused(result, "TERRAFORM", "ECHEANCE")

    def test_copie_relue_differente_ne_detruit_rien(self):
        result = self.run_code('s3_copy() { [[ "$2" != s3://* ]] && echo autre >"$2"; return 0; }; cmd_stop')
        self.assert_refused(result, "TERRAFORM")

    def test_volume_restant_est_un_echec(self):
        result = self.run_code("VOLUMES=vol-exemple; cmd_stop")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("vol-exemple", result.stdout + result.stderr)

    def test_elk_rattache_refuse_avant_toute_action(self):
        result = self.run_code("ELK=1; cmd_stop")
        self.assert_refused(result, "TERRAFORM", "BACKUP")

    def test_abandon_apres_une_ouverture_ratee_detruit_sans_sauvegarder(self):
        result = self.run_code("DEADLINE=; cmd_abandon")
        self.assert_ok(result)
        self.assertIn("TERRAFORM cluster destroy", result.stdout)
        self.assertNotIn("derniere.dump", result.stdout)

    def test_sans_cluster_l_etat_de_l_application_est_oublie_sans_la_detruire(self):
        result = self.run_code("""CLUSTER=; DEADLINE=; state_resources() { echo module.platform.x; }
forget_resources() { echo "OUBLI $*"; }; cmd_stop --sans-sauvegarde""")
        self.assertIn("OUBLI app module.platform.x", result.stdout)
        self.assertNotIn("TERRAFORM app destroy", result.stdout)

    def test_le_staging_ne_touche_a_rien_de_la_production(self):
        result = self.run_code('CLUSTER=; DEADLINE=; STAGING=; KEYS=; cmd_start v1.2.3; echo "$name $namespace $session_prefix"',
                               EKS_ENV="staging")
        self.assert_ok(result)
        # Cluster, seaux, rôles et rôle de la CI portent un nom qui n'est ni celui de la production ni celui du staging EC2.
        self.assertIn("microcrm-eks-staging microcrm-staging sessions", result.stdout)

    def test_environnement_inconnu_refuse(self):
        result = subprocess.run(["bash", str(SCRIPT), "status"], env={**os.environ, "EKS_ENV": "dev"},
                                capture_output=True, text=True, check=False, timeout=30)
        self.assertEqual(result.returncode, 2)
        self.assertIn("staging ou production", result.stderr)

    def test_commande_inconnue(self):
        result = subprocess.run(["bash", str(SCRIPT), "supprimer"], capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 2)
        self.assertIn("Usage", result.stderr)


if __name__ == "__main__":
    unittest.main()
