"""Garde-fous de scripts/aws/staging_aws.sh, sans compte AWS : usage, refus de vider un compartiment étranger, échec d'une
lecture d'empreintes, images en service différentes de la version attendue."""

import base64
import json
import os
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "aws" / "staging_aws.sh"


def run(code):
    """Source le script (rien n'est lancé), puis exécute `code`. `aws` et `github` sont remplacés par des fonctions.
    GITHUB_ACTIONS est retiré de l'environnement : sur un poste comme dans la CI, ces tests visent le mode `aws login` ;
    le mode CI est testé à part, en le posant explicitement."""
    fakes = 'aws() { echo "APPEL aws $*"; }; github() { return 1; }'
    env = {key: value for key, value in os.environ.items() if key != "GITHUB_ACTIONS"}
    return subprocess.run(["bash", "-c", f'. "{SCRIPT}"; {fakes}; {code}'], capture_output=True, text=True, check=False,
                          env=env)


class StagingAwsTest(unittest.TestCase):
    def test_commande_inconnue(self):
        result = subprocess.run(["bash", str(SCRIPT), "supprimer"], capture_output=True, text=True, check=False)
        self.assertEqual(result.returncode, 2)
        self.assertIn("Usage", result.stderr)

    def test_en_ci_les_identifiants_de_l_etape_oidc_sont_gardes(self):
        # Sans GITHUB_ACTIONS, credentials() sourcerait le script `aws login`, qui retire les AWS_* : ici elles doivent rester.
        result = run('GITHUB_ACTIONS=true AWS_ACCESS_KEY_ID=de-l-etape; aws() { echo "cle=$AWS_ACCESS_KEY_ID"; }; '
                     'credentials; echo "reste=$AWS_ACCESS_KEY_ID"; check_session')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("reste=de-l-etape", result.stdout)
        self.assertIn("rôle pris par OIDC", result.stdout)

    def test_un_profil_choisi_sert_aux_identifiants_puis_disparait(self):
        # Avec AWS_PROFILE encore défini, Terraform et Ansible reprennent le profil au lieu des identifiants chargés, et
        # Terraform ne sait pas prendre un rôle à partir d'une session `aws login` (rôle d'essai, 10/12/2026).
        with tempfile.TemporaryDirectory() as folder:
            helper = Path(folder) / "scripts" / "aws" / "env_credentials.sh"
            helper.parent.mkdir(parents=True)
            helper.write_text('echo "${AWS_PROFILE:-aucun}" >>"$root/demandes"\n')
            result = run(f'export AWS_PROFILE=essai; . "{SCRIPT}"; root="{folder}"; aws() {{ :; }}; '
                         'credentials; credentials; echo "reste=${AWS_PROFILE:-aucun}"')
            asked = (Path(folder) / "demandes").read_text().split()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(asked, ["essai", "essai"])
        self.assertIn("reste=aucun", result.stdout)

    def garde(self, avant='', aws='aws() { :; }', github='github() { :; }'):
        """check_no_other_staging, sans état local (sauf si `avant` en pose un)."""
        return run(f'state=/inexistant; credentials() {{ :; }}; {aws}; {github}; {avant} '
                   'check_no_other_staging; echo "LIBRE"')

    def test_garde_libre_quand_rien_n_existe(self):
        result = self.garde()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("LIBRE", result.stdout)

    def test_garde_refuse_si_un_staging_existe_ailleurs(self):
        result = self.garde(aws='aws() { echo vpc-123; }')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("LIBRE", result.stdout)
        self.assertIn("vpc-123", result.stderr)

    def test_garde_refuse_si_un_cycle_tourne_en_ci(self):
        result = self.garde(github='github() { echo 4242; }')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("4242", result.stderr)

    def test_en_ci_la_garde_ne_se_prend_pas_pour_un_autre_cycle(self):
        result = self.garde(avant='GITHUB_ACTIONS=true;', github='github() { echo 4242; }')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_garde_laisse_reprendre_son_propre_staging(self):
        with tempfile.NamedTemporaryFile() as state:
            result = self.garde(avant=f'state={state.name}; terraform() {{ echo aws_vpc.this; }};',
                                aws='aws() { echo vpc-123; }')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_un_refus_de_la_garde_ne_detruit_rien(self):
        result = run('credentials() { :; }; check_no_other_staging() { fail "déjà pris"; }; '
                     'cmd_destroy() { echo "DESTRUCTION"; }; cmd_all')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("DESTRUCTION", result.stdout)

    def test_ne_vide_jamais_un_compartiment_de_production(self):
        result = run("empty_bucket microcrm-sauvegardes-compte-eu-north-1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("APPEL aws", result.stdout)

    def test_version_sans_empreintes(self):
        result = run('pair=$(digests v0.0.0); echo "SUITE"')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("SUITE", result.stdout)

    def test_un_echec_en_cours_de_cycle_detruit_quand_meme(self):
        result = run('credentials() { :; }; check_no_other_staging() { :; }; cmd_create() { fail "panne simulée"; }; cmd_destroy() { echo "DESTRUCTION"; }; cmd_all')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("DESTRUCTION", result.stdout)
        self.assertIn("RÉSULTAT : ÉCHEC", result.stdout)

    def test_une_destruction_ratee_est_signalee(self):
        result = run('credentials() { :; }; check_no_other_staging() { :; }; from=a to=b; cmd_create() { :; }; cmd_test() { :; }; cmd_upgrade() { :; }; '
                     'cmd_destroy() { false; echo "SUITE"; }; cmd_all')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("SUITE", result.stdout)
        self.assertIn("RÉSULTAT : ÉCHEC", result.stdout)

    def test_keep_garde_le_staging(self):
        result = run('credentials() { :; }; check_no_other_staging() { :; }; from=a to=b KEEP=1; cmd_create() { :; }; cmd_test() { :; }; cmd_upgrade() { :; }; '
                     'cmd_destroy() { echo "DESTRUCTION"; }; cmd_all')
        self.assertEqual(result.returncode, 0)
        self.assertNotIn("DESTRUCTION", result.stdout)
        self.assertIn("FACTURÉ", result.stdout)

    def test_la_creation_configure_la_machine_avec_la_version_de_depart(self):
        result = run('check_no_other_staging() { :; }; from_front=sha256:aa from_back=sha256:bb repository=Exemple/Depot; check_alert_email() { :; }; '
                     'check_session() { :; }; resolve_versions() { :; }; tf_init() { :; }; tf_logged() { :; }; '
                     'terraform() { echo aws_instance.app; }; wait_for_instance() { echo "PRETE"; }; remote() { echo "DISTANT $1"; }; '
                     'configure() { echo "ANSIBLE $1 $2"; }; cmd_create')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertLess(result.stdout.index("PRETE"), result.stdout.index("ANSIBLE sha256:aa sha256:bb"))
        self.assertLess(result.stdout.index("ANSIBLE"), result.stdout.index("DISTANT microcrm status"))

    def test_images_attendues_en_service(self):
        result = run('remote() { echo "x/microcrm-front@sha256:aa"; echo "x/microcrm-back@sha256:bb"; }; '
                     'check_images sha256:aa sha256:bb')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_une_ancienne_image_en_service_est_refusee(self):
        result = run('remote() { echo "x/microcrm-front@sha256:aa"; echo "x/microcrm-back@sha256:ancienne"; }; '
                     'check_images sha256:aa sha256:bb; echo "SUITE"')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("SUITE", result.stdout)
        self.assertIn("attendue pour : back", result.stderr)

    def test_la_destruction_ne_depend_pas_de_github(self):
        result = run('ALERT_EMAIL=a@example.net; terraform() { echo "TERRAFORM $*"; }; tf destroy -auto-approve')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("destroy", result.stdout)
        self.assertNotIn("digest", result.stdout)

    def test_ctrl_c_detruit_et_garde_les_traces(self):
        with tempfile.TemporaryDirectory() as folder:
            code = (f'. "{SCRIPT}"; root="{folder}"; credentials() {{ :; }}; check_no_other_staging() {{ :; }}; cmd_create() {{ log "EN COURS"; sleep 20; }}; '
                    'cmd_destroy() { echo "DESTRUCTION compte 123456789012"; }; open_journal all; cmd_all')
            process = subprocess.Popen(["bash", "-c", code], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                       start_new_session=True)
            for line in process.stdout:
                if "EN COURS" in line:
                    break
            time.sleep(0.2)
            os.killpg(process.pid, signal.SIGINT)  # comme un Ctrl+C : tout le groupe reçoit le signal
            process.communicate(timeout=30)
            journal = next(Path(folder).glob("logs/staging-aws/*-all.log")).read_text()
        self.assertIn("DESTRUCTION compte <compte>", journal)
        self.assertIn("RÉSULTAT : ÉCHEC", journal)

    def session(self, login_epoch):
        """Lance check_session avec une heure de login simulée (vide : cache illisible)."""
        return run(f'login_time() {{ echo "{login_epoch}"; }}; credentials() {{ :; }}; check_session')

    def test_session_recente_acceptee(self):
        result = self.session(int(time.time()) - 600)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("dernier aws login :", result.stdout)

    def test_session_trop_ancienne_refusee(self):
        result = self.session(int(time.time()) - 12 * 3600)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("session trop ancienne", result.stderr)

    def test_heure_de_login_illisible_signalee_sans_refus(self):
        result = self.session("")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("illisible", result.stdout)

    def test_lecture_de_l_heure_de_login_dans_le_cache(self):
        with tempfile.TemporaryDirectory() as home:
            cache = Path(home) / ".aws/login/cache"
            cache.mkdir(parents=True)
            payload = base64.urlsafe_b64encode(json.dumps({"iat": 1796812895}).encode()).decode().rstrip("=")
            (cache / "session.json").write_text(json.dumps({"idToken": f"x.{payload}.y"}))
            result = subprocess.run(["bash", "-c", f'. "{SCRIPT}"; login_time'], env={**os.environ, "HOME": home},
                                    capture_output=True, text=True, check=False)
        self.assertEqual(result.stdout.strip(), "1796812895")

    def test_la_destruction_n_exige_pas_une_session_recente(self):
        result = run('login_log=/inexistant; credentials() { :; }; grep -c check_session <<<"$(declare -f cmd_destroy)"')
        self.assertEqual(result.stdout.strip(), "0")


class StagingStatusTest(unittest.TestCase):
    def cycle_end(self, previous):
        return run('github() { echo "APPEL github $*" >&2; echo abc123; }; to=v1.2.3 from=v1.2.2 KEEP=1; '
                   f'{previous}; end_of_cycle')

    def test_un_cycle_reussi_est_note_sur_la_version(self):
        result = self.cycle_end("true")
        self.assertIn("repos/{owner}/{repo}/commits/v1.2.3", result.stdout + result.stderr)

    def test_un_cycle_en_echec_n_est_pas_note(self):
        result = self.cycle_end("(exit 3)")
        self.assertNotIn("statuses", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
