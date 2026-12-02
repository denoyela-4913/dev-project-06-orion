"""Premier démarrage de l'instance AWS : les téléchargements sont retentés.

La fonction de reprise est extraite du modèle Terraform puis exécutée avec Bash ; les commandes réelles ne sont pas
lancées.
"""

import re
import subprocess
import unittest
from pathlib import Path

TEMPLATE = Path(__file__).resolve().parent.parent / "deploy" / "terraform" / "aws" / "files" / "user_data.sh.tftpl"
# Échoue tant que le nombre d'appels ne dépasse pas $1 ; `sleep` est neutralisé pour ne pas attendre.
FLAKY = 'sleep() { :; }\ncalls=0\nflaky() { calls=$((calls + 1)); [[ $calls -gt $1 ]]; }\n'


class FirstBootRetry(unittest.TestCase):
    def run_retry(self, failures):
        found = re.search(r"^retry\(\) \{\n.*?^\}\n", TEMPLATE.read_text(), flags=re.M | re.S)
        self.assertIsNotNone(found, "pas de fonction retry dans le script de premier démarrage")
        script = f"set -euo pipefail\n{found.group(0)}{FLAKY}retry flaky {failures}\necho appels=$calls\n"
        return subprocess.run(["bash", "-c", script], capture_output=True, text=True, timeout=30, check=False)

    def test_downloads_are_retried(self):
        lines = TEMPLATE.read_text().splitlines()
        for command in ("apt-get update", "apt-get install -y docker.io docker-compose-v2",
                        "snap install aws-cli --classic"):
            self.assertIn(f"retry {command}", lines)

    def test_succeeds_after_transient_failures(self):
        result = self.run_retry(3)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("appels=4", result.stdout)

    def test_gives_up_after_a_bounded_number_of_attempts(self):
        result = self.run_retry(1000)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("appels=", result.stdout)
        self.assertEqual(result.stderr.count("échoué"), 8)


if __name__ == "__main__":
    unittest.main()
