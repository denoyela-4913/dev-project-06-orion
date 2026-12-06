"""Rôle `microcrm` : des empreintes sans préfixe de registre arrêtent Ansible avant toute écriture.

Essai AWS du 03/12/2026 : sans `microcrm_image_prefix`, le rôle réécrivait images.env avec des noms d'images sans
registre, puis échouait en recréant le back.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TASKS = ROOT / "deploy" / "ansible" / "roles" / "microcrm" / "tasks" / "main.yml"


class ImagePrefixRequired(unittest.TestCase):
    def test_the_role_checks_the_prefix_before_writing_anything(self):
        text = TASKS.read_text()
        first_task = text[text.index("- name:"):].split("\n- name:")[0]
        self.assertIn("ansible.builtin.assert", first_task)
        self.assertIn("microcrm_image_prefix | length > 0", first_task)

    def test_the_documented_command_gives_the_prefix(self):
        self.assertIn("-e microcrm_image_prefix=", (ROOT / "deploy" / "ansible" / "README.md").read_text())


if __name__ == "__main__":
    unittest.main()
