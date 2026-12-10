"""Configuration de la machine : les téléchargements sont retentés.

Au premier déploiement (01/12/2026), le magasin snap ne répondait qu'une fois sur deux et toute l'installation s'est
arrêtée. Chaque tâche Ansible qui télécharge porte donc des reprises bornées.
"""

import re
import unittest
from pathlib import Path

ANSIBLE = Path(__file__).resolve().parent.parent / "deploy" / "ansible"
DOWNLOAD = re.compile(r"^\s+(ansible\.builtin\.apt|community\.general\.snap):", flags=re.M)


class DownloadRetries(unittest.TestCase):
    def test_every_download_of_the_application_machine_is_retried(self):
        found = 0
        for role in ("docker", "aws_cli", "durcissement"):
            text = (ANSIBLE / "roles" / role / "tasks" / "main.yml").read_text()
            for task in re.split(r"^- ", text, flags=re.M):
                if DOWNLOAD.search(task):
                    found += 1
                    with self.subTest(role=role, task=task.splitlines()[0]):
                        for keyword in ("retries:", "delay:", "until:"):
                            self.assertIn(keyword, task)
        self.assertEqual(found, 3)

    def test_the_number_of_attempts_is_bounded(self):
        self.assertIn("download_retries: 8\n", (ANSIBLE / "group_vars" / "all.yml").read_text())


if __name__ == "__main__":
    unittest.main()
