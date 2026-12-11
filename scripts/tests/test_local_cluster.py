"""Cluster du poste et déploiement local : définition unique, et garde-fous.

Les outils (kind, minikube, kubectl, helm, terraform, docker) sont remplacés par de faux programmes qui notent leurs
appels : aucun cluster n'est créé ni touché.
"""

import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "deploy" / "local" / "kind.yaml"
IMAGE = r"kindest/node:v1\.36\.\d+@sha256:[0-9a-f]{64}"


class Definition(unittest.TestCase):
    def test_deux_noeuds_de_travail_comme_sur_eks_avec_une_seule_image_epinglee(self):
        text = CONFIG.read_text()
        self.assertEqual(len(re.findall(r"- role: worker", text)), 2)
        images = re.findall(r"image: (\S+)", text)
        self.assertEqual(len(images), 3)
        self.assertEqual(len(set(images)), 1)
        self.assertRegex(images[0], f"^{IMAGE}$")

    def test_le_port_de_l_api_est_fixe(self):
        self.assertRegex(CONFIG.read_text(), r"\n  apiServerPort: \d+\n")

    def test_aucun_workflow_ne_redit_la_version_du_cluster(self):
        for path in (ROOT / ".github" / "workflows").glob("*.yml"):
            with self.subTest(workflow=path.name):
                self.assertNotRegex(path.read_text(), r"kindest/node|kubernetes-version")


class LocalCase(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.bin = Path(directory.name)
        self.state = self.bin / "state"
        self.log = self.bin / "calls.log"
        for tool in ("kind", "minikube", "docker", "helm", "terraform"):
            self.fake(tool)
        self.context("kind-orion")

    def fake(self, name, body=""):
        path = self.bin / name
        path.write_text(f'#!/bin/sh\necho "{name} $*" >> "{self.log}"\n{body}\n')
        path.chmod(0o755)

    def context(self, name, otherwise=""):
        self.fake("kubectl", f'if [ "$1 $2" = "config current-context" ]; then echo {name}; else :; {otherwise}\nfi')

    def run_script(self, *command, **variables):
        env = {key: value for key, value in os.environ.items() if key not in ("LOCAL_CLUSTER", "KUBECONFIG")}
        env.update(PATH=f"{self.bin}{os.pathsep}{env['PATH']}", LOCAL_STATE_DIR=str(self.state), **variables)
        return subprocess.run([str(ROOT / "scripts" / command[0]), *command[1:]], env=env, capture_output=True,
                              text=True, timeout=30)

    def calls(self):
        return self.log.read_text() if self.log.exists() else ""


class Cluster(LocalCase):
    def test_arguments_refuses_avant_toute_action(self):
        for command, variables in (
            (("local/cluster.sh",), {}),
            (("local/cluster.sh", "delete"), {}),
            (("local/cluster.sh", "up", "docker"), {}),
            (("local/cluster.sh", "up"), {"LOCAL_CLUSTER": "k3s"}),
            (("local/deploy.sh", "production"), {}),
            (("local/deploy.sh", "staging", "remove"), {}),
        ):
            with self.subTest(command=command, variables=variables):
                result = self.run_script(*command, **variables)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertEqual(self.calls(), "")

    def test_kind_par_defaut_cree_le_cluster_decrit_dans_le_depot(self):
        result = self.run_script("local/cluster.sh", "up")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertRegex(self.calls(), r"kind create cluster --config \S*deploy/local/kind\.yaml")
        self.assertNotIn("minikube", self.calls())

    def test_un_cluster_existant_n_est_pas_recree(self):
        self.fake("kind", 'if [ "$1 $2" = "get clusters" ]; then echo orion; fi')
        result = self.run_script("local/cluster.sh", "up")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("create cluster", self.calls())

    def test_minikube_prend_la_meme_version_et_son_propre_profil(self):
        self.fake("minikube", 'if [ "$1" = status ]; then exit 1; fi')
        result = self.run_script("local/cluster.sh", "up", "minikube")
        self.assertEqual(result.returncode, 0, result.stderr)
        version = re.search(r"kindest/node:(v[0-9.]+)@", CONFIG.read_text()).group(1)
        self.assertRegex(self.calls(), rf"minikube start -p orion --kubernetes-version={version} --cni=calico")
        for line in self.calls().splitlines():
            if line.startswith("minikube "):
                self.assertIn("-p orion", line, "le profil par défaut du poste n'est jamais touché")

    def test_un_nouveau_cluster_oublie_l_etat_de_l_ancien(self):
        old = self.state / "kind-orion" / "staging.tfstate"
        old.parent.mkdir(parents=True)
        old.write_text("{}")
        result = self.run_script("local/cluster.sh", "up")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(old.exists())


class Deploiement(LocalCase):
    def setUp(self):
        super().setUp()
        self.fake("kind", 'if [ "$1 $2" = "get clusters" ]; then echo orion; fi')

    def test_un_autre_cluster_n_est_jamais_touche(self):
        for action in ((), ("destroy",)):
            with self.subTest(action=action):
                self.context("production-cluster")
                result = self.run_script("local/deploy.sh", "staging", *action)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("kind-orion", result.stderr)
                for tool in ("terraform", "helm", "docker"):
                    self.assertNotIn(f"{tool} ", self.calls())

    def test_pas_de_mise_a_niveau_du_staging_sans_sauvegarde(self):
        # La release existe (helm répond), la sauvegarde échoue (kubectl échoue hors current-context).
        self.context("kind-orion", otherwise="exit 1")
        result = self.run_script("local/deploy.sh", "staging", SKIP_BUILD="1", BACKUP_DIR=str(self.bin / "backups"),
                                 SMOKE_TIMEOUT="0")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Aucune sauvegarde", result.stderr)
        self.assertNotIn("apply", self.calls())

    def test_le_dev_s_installe_avec_ses_valeurs_et_son_etat(self):
        self.fake("helm", "exit 1")
        self.fake("curl", "exit 0")
        result = self.run_script("local/deploy.sh", "dev", SKIP_BUILD="1", SMOKE_TIMEOUT="0")
        self.assertIn(f"-backend-config=path={self.state}/kind-orion/dev.tfstate", self.calls(), result.stderr)
        apply = next(line for line in self.calls().splitlines() if " apply " in line)
        self.assertIn("stacks/local/application", apply)
        self.assertIn("-var-file=envs/dev.public.tfvars", apply)
        self.assertIn("kube_context=kind-orion", apply)


if __name__ == "__main__":
    unittest.main()
