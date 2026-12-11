"""Rôle `elk_sources` : les mots de passe et certificats du poste ne partent jamais sur l'instance ELK.

`community.general.archive` prend tout le contenu d'un dossier listé dans `path` : son `exclude_path` n'écarte que des
chemins de cette liste, pas des fichiers à l'intérieur. La liste désigne donc ce qui part, et ce test la rejoue sur une
arborescence faite des fichiers suivis par Git et de secrets factices.
"""

import glob
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TASKS = ROOT / "deploy" / "ansible" / "roles" / "elk_sources" / "tasks" / "main.yml"
SECRETS = ("deploy/elk/.env", "deploy/elk/certs/ca/ca.key", "deploy/elk/certs/kibana/node.key")


def tracked_files():
    command = ["git", "ls-files", "deploy/elk", "scripts/elk"]
    return subprocess.run(command, cwd=ROOT, check=True, capture_output=True, text=True).stdout.splitlines()


def yaml_list(task, key):
    block = re.search(rf"^    {key}:\n((?:      - .*\n)+)", task, re.MULTILINE)
    if not block:
        return []
    return re.findall(r'- "\{\{ elk_sources_root \}\}/(.+)"', block.group(1))


def archived_files(root):
    """Ce que le module met dans l'archive : motifs développés, exclusions sur ces chemins-là, dossiers entiers."""
    task = TASKS.read_text().split("\n- name:")[1]
    expand = lambda patterns: {Path(found) for pattern in patterns for found in glob.glob(str(root / pattern))}
    listed = expand(yaml_list(task, "path")) - expand(yaml_list(task, "exclude_path"))
    files = set()
    for path in listed:
        files.update(path.rglob("*") if path.is_dir() else [path])
    return {file.relative_to(root).as_posix() for file in files if file.is_file()}


class ElkSources(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        for name in [*tracked_files(), *SECRETS]:
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            (root / name).touch()
        self.archived = archived_files(root)

    def test_the_workstation_secrets_stay_on_the_workstation(self):
        self.assertEqual(set(), self.archived & set(SECRETS))

    def test_every_tracked_elk_file_is_deposited(self):
        # .gitignore ne sert qu'à Git : l'instance n'a pas de clone.
        needed = {name for name in tracked_files() if not name.endswith("/.gitignore")}
        self.assertEqual(set(), needed - self.archived)


if __name__ == "__main__":
    unittest.main()
