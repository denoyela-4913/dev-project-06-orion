"""Droits des fichiers posés sur la machine : rien pour les autres comptes, sauf exception écrite et justifiée.

Sonar (ansible:S2612) signale tout droit accordé aux « autres ». Les fichiers de l'application ne servent qu'à root ;
les exceptions sont des fichiers du système, marqués `# NOSONAR : raison`.
"""

import re
import unittest
from pathlib import Path

DEPLOY = Path(__file__).resolve().parent.parent / "deploy"
ROLES = DEPLOY / "ansible" / "roles"
MODE = re.compile(r'^\s*mode:\s*"?0?[0-7]{2}([0-7])"?(.*)$')


class MachinePermissions(unittest.TestCase):
    def test_ansible_grants_nothing_to_others_without_a_written_reason(self):
        for tasks in sorted(ROLES.glob("*/tasks/*.yml")):
            for number, line in enumerate(tasks.read_text().splitlines(), start=1):
                found = MODE.match(line)
                if found and found.group(1) != "0":
                    with self.subTest(file=str(tasks.relative_to(DEPLOY)), line=number):
                        self.assertRegex(found.group(2), r"# NOSONAR : \S+")


if __name__ == "__main__":
    unittest.main()
