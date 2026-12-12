"""Garde-fous de scripts/aws/staging_eks.sh (répétition de la production sur un cluster EKS jetable), sans compte AWS ni
cluster : le script est sourcé et ses accès (cluster, déploiement, GitHub, base) sont remplacés par des fonctions qui notent
leurs appels."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "aws" / "staging_eks.sh"

FAKES = """
credentials() { :; }
check_tools() { :; }
open_journal() { :; }
CLUSTER=${CLUSTER:-} START_STATUS=${START_STATUS:-0} STOP_STATUS=${STOP_STATUS:-0} WITNESS_STATUS=${WITNESS_STATUS:-0}
cluster() { echo "$CLUSTER"; }
github() { echo "sha-de-la-version"; }
cmd_start() { echo "START $*"; return "$START_STATUS"; }
cmd_stop() { echo "STOP $*"; return "$STOP_STATUS"; }
witness_round_trip() { echo "TEMOIN"; return "$WITNESS_STATUS"; }
record_success() { echo "STATUT $version"; }
"""

# Pour le parcours de la donnée témoin : une « base » faite d'un fichier, qui contient l'adresse ou non.
ROUND_TRIP = """
credentials() { :; }
log() { echo "$*"; }
namespace=microcrm-staging
BASE=$(mktemp)
RESTORE_BRINGS_BACK=1
persons() {
  if [[ -s "$BASE" ]]; then
    echo '{"_embedded":{"persons":[{"email":"'"$witness"'","_links":{"self":{"href":"http://x/api/persons/7"}}}]}}'
  else
    echo '{"_embedded":{"persons":[]}}'
  fi
}
api() {
  case "$*" in
    *"-X POST"*) echo "ECRIT" ; echo "$witness" >"$BASE" ;;
    *"-X DELETE"*) echo "EFFACE ${*: -1}"; : >"$BASE" ;;
  esac
}
db_backup() { echo "SAUVEGARDE"; echo donnees >"$1/microcrm.dump"; }
db_restore() { echo "REPRISE"; if [[ $RESTORE_BRINGS_BACK == 1 ]]; then echo "$witness" >"$BASE"; fi; }
"""

# Une copie de session déjà restaurée peut contenir le témoin d'un essai précédent : l'API rend une entrée par ligne.
LEFTOVER = """
echo temoin-staging-aws@example.org >"$BASE"
persons() {
  python3 -c 'import json, sys
print(json.dumps({"_embedded": {"persons": [
    {"email": mail, "_links": {"self": {"href": f"http://x/api/persons/{number}"}}}
    for number, mail in enumerate(sys.stdin.read().split(), 1)]}}))' <"$BASE"
}
api() {
  case "$*" in
    *"-X POST"*) echo "$witness" >>"$BASE" ;;
    *"-X DELETE"*) local url=${*: -1}; sed -i "${url##*/}d" "$BASE" ;;
  esac
}
db_backup() { cp "$BASE" "$1/microcrm.dump"; }
db_restore() { cp "$1" "$BASE"; }
"""


class StagingEksTest(unittest.TestCase):
    def run_code(self, code, fakes=FAKES, **environment):
        env = {key: value for key, value in os.environ.items() if key not in ("GITHUB_ACTIONS", "EKS_ENV", "KEEP")}
        env.update(environment)
        return subprocess.run(["bash", "-c", f'. "{SCRIPT}"\n{fakes}\n{code}'], env=env, capture_output=True, text=True,
                              check=False, timeout=30)

    def assert_order(self, output, *steps):
        positions = [output.index(step) for step in steps]
        self.assertEqual(positions, sorted(positions), output)

    def test_cycle_complet_cree_essaie_detruit_puis_pose_le_statut(self):
        result = self.run_code("cmd_all v1.2.3")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assert_order(result.stdout, "START v1.2.3", "TEMOIN", "STOP --sans-sauvegarde", "STATUT v1.2.3")

    def test_sans_version_la_derniere_release_est_prise(self):
        result = self.run_code('github() { echo v9.9.9; }; cmd_all')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("START v9.9.9", result.stdout)

    def test_un_echec_detruit_quand_meme_et_ne_pose_pas_le_statut(self):
        for variable in ("START_STATUS", "WITNESS_STATUS"):
            with self.subTest(echec=variable):
                result = self.run_code("cmd_all v1.2.3", **{variable: "1"})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("STOP --sans-sauvegarde", result.stdout)
                self.assertNotIn("STATUT", result.stdout)

    def test_une_destruction_qui_echoue_n_est_pas_un_succes(self):
        result = self.run_code("cmd_all v1.2.3", STOP_STATUS="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("STATUT", result.stdout)

    def test_keep_garde_le_cluster(self):
        result = self.run_code("cmd_all v1.2.3", KEEP="1")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("STOP", result.stdout)
        self.assertIn("FACTURÉ", result.stdout)

    def test_un_cluster_existant_est_refuse_et_rien_n_est_detruit(self):
        result = self.run_code("cmd_all v1.2.3", CLUSTER="microcrm-eks-staging")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("START", result.stdout)
        self.assertNotIn("STOP", result.stdout)

    def test_version_mal_formee_refusee(self):
        result = self.run_code("cmd_all latest")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("START", result.stdout)

    def test_tout_porte_le_nom_du_staging_eks(self):
        result = self.run_code('echo "$name $namespace $environment"')
        self.assertIn("microcrm-eks-staging microcrm-staging staging", result.stdout)

    def test_la_donnee_temoin_est_ecrite_sauvegardee_effacee_puis_reprise(self):
        result = self.run_code("witness_round_trip", ROUND_TRIP)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assert_order(result.stdout, "ECRIT", "SAUVEGARDE", "EFFACE", "REPRISE", "revenue avec la sauvegarde")
        self.assertIn("/api/persons/7", result.stdout)

    def test_une_reprise_qui_ne_rend_pas_la_donnee_echoue(self):
        result = self.run_code("RESTORE_BRINGS_BACK=0; witness_round_trip", ROUND_TRIP)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("n'est pas revenue", result.stdout + result.stderr)

    def test_le_temoin_d_un_essai_precedent_ne_fait_pas_echouer_le_suivant(self):
        result = self.run_code("witness_round_trip", ROUND_TRIP + LEFTOVER)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("revenue avec la sauvegarde", result.stdout)

    def test_usage(self):
        for arguments in ((), ("supprimer",)):
            with self.subTest(arguments=arguments):
                result = subprocess.run(["bash", str(SCRIPT), *arguments], capture_output=True, text=True, check=False,
                                        timeout=30)
                self.assertEqual(result.returncode, 2)
                self.assertIn("Usage", result.stderr)


if __name__ == "__main__":
    unittest.main()
