"""Découpe du Terraform Kubernetes : un fichier par sujet, et des environnements qui ne diffèrent que par leurs valeurs."""

import re
import subprocess
import unittest
from pathlib import Path

TERRAFORM = Path(__file__).resolve().parents[2] / "deploy" / "terraform"
MODULES = TERRAFORM / "modules" / "kubernetes"
STACKS = TERRAFORM / "stacks"
LOCAL = STACKS / "local" / "application"
EKS = STACKS / "aws" / "eks-application"
MAX_LINES = 150


def sources():
    found = [path for root in (MODULES, STACKS) for path in root.rglob("*.tf") if ".terraform" not in path.parts]
    assert found, "aucun fichier Terraform trouvé"
    return found


def values(path):
    """Affectations d'un fichier .tfvars, commentaires et lignes vides ôtés."""
    return [line.strip() for line in path.read_text().splitlines() if line.strip() and not line.startswith("#")]


class Decoupe(unittest.TestCase):
    def test_les_modules_et_les_dossiers_appliques_existent(self):
        for name in ("platform", "database", "release", "application"):
            with self.subTest(module=name):
                self.assertTrue((MODULES / name / "versions.tf").is_file())
        for stack in (LOCAL, EKS):
            with self.subTest(stack=stack.name):
                self.assertTrue((stack / "backend.tf").is_file())

    def test_un_main_tf_ne_fait_qu_appeler_des_modules(self):
        for path in sources():
            if path.name == "main.tf":
                with self.subTest(path=str(path.relative_to(TERRAFORM))):
                    self.assertNotRegex(path.read_text(), re.compile(r"^(resource|data) ", re.M))

    def test_aucun_fichier_n_est_un_fourre_tout(self):
        # Terraform ne coupe pas un bloc en deux : seul un fichier d'un seul bloc peut être plus long.
        for path in sources():
            text = path.read_text()
            if len(re.findall(r"^[a-z]", text, re.M)) > 1:
                with self.subTest(path=str(path.relative_to(TERRAFORM))):
                    self.assertLessEqual(len(text.splitlines()), MAX_LINES)


class Environnements(unittest.TestCase):
    def test_staging_et_production_ne_different_que_par_leur_nom(self):
        for path, name in ((LOCAL / "envs" / "staging.public.tfvars", "staging"), (EKS / "envs" / "staging.public.tfvars", "staging"),
                           (EKS / "envs" / "production.public.tfvars", "production")):
            with self.subTest(path=str(path.relative_to(TERRAFORM))):
                self.assertEqual(values(path), [f'environment = "{name}"'])

    def test_git_suit_tous_les_fichiers_de_valeurs(self):
        # .gitignore écarte les *.tfvars privés par leur nom : ceux d'un environnement ne doivent pas tomber dedans.
        files = [str(path) for path in STACKS.rglob("envs/*")]
        self.assertEqual(len(files), 4)
        # « public » : le nom dit que le contenu sera publié, et aucune règle faite pour des valeurs privées ne l'écarte.
        self.assertEqual([name for name in files if not name.endswith(".public.tfvars")], [])
        # Code 1 : aucun des fichiers n'est ignoré.
        ignored = subprocess.run(["git", "check-ignore", "--no-index", *files], cwd=TERRAFORM, capture_output=True,
                                 text=True)
        self.assertEqual((ignored.returncode, ignored.stdout), (1, ""))

    def test_le_poste_n_a_pas_de_production(self):
        self.assertEqual(sorted(path.name for path in (LOCAL / "envs").iterdir()), ["dev.public.tfvars", "staging.public.tfvars"])


if __name__ == "__main__":
    unittest.main()
