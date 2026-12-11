"""Titres repliables des journaux : lib_log.sh, et les étapes du job `staging`."""

import os
import re
import shutil
import subprocess
import unittest

from test_shell_scripts import SCRIPTS, ScriptCase

DEPLOY = [
    "dev : déployer et smoke test",
    "dev : supprimer",
    "staging : déployer et smoke test",
    "staging : backup + restore, rollback",
    "staging : réplicas (perte d'un pod, rolling update)",
    "staging : réseau (base inaccessible depuis le front)",
    "staging : supprimer",
]
# Variables qui changeraient le scénario : ces tests tournent aussi dans la CI et sur un poste configuré.
SCENARIO_VARIABLES = (
    "GITHUB_ACTIONS", "GITHUB_OUTPUT", "GITHUB_SHA", "PLANNED", "ENVIRONMENTS", "RECOVERY", "BACK_DIGEST",
    "FRONT_DIGEST", "IMAGE_PULL_SECRET", "LOCAL_CLUSTER",
)


def groups(output):
    return [line.removeprefix("::group::") for line in output.splitlines() if line.startswith("::group::")]


class StagingTreeCase(ScriptCase):
    """Les vrais scripts, copiés à part ; les essais, appelés par leur chemin, y sont remplacés par des faux."""

    def setUp(self):
        super().setUp()
        self.tree = self.bin / "tree"
        for name in ("deploy/deploy_demo.sh", "ci/staging.sh", "lib/lib_log.sh", "lib/lib_cluster.sh",
                     "lib/lib_tf_local.sh"):
            target = self.tree / "scripts" / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(SCRIPTS / name, target)
        for name in ("deploy/verify_deployment.sh", "essais/essai_reprise.sh", "essais/essai_replicas.sh",
                     "essais/essai_reseau.sh"):
            self.fake_tree_script(name)
        self.fake("terraform")
        self.fake("kind", 'if [ "$1 $2" = "get clusters" ]; then echo orion; fi')
        self.fake("kubectl", 'case "$1 $2" in "config current-context") echo kind-orion ;; '
                             '"get namespace") exit 1 ;; esac')

    def fake_tree_script(self, name, body=""):
        path = self.tree / "scripts" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f'#!/bin/sh\necho "{name} $*" >> "{self.log}"\n{body}\n')
        path.chmod(0o755)

    def run_tree(self, script, *args, merged=False, **variables):
        env = {key: value for key, value in os.environ.items() if key not in SCENARIO_VARIABLES}
        env["PATH"] = f"{self.bin}{os.pathsep}{env['PATH']}"
        return subprocess.run(
            [str(self.tree / "scripts" / script), *args], env={**env, **variables}, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT if merged else subprocess.PIPE, text=True, timeout=30,
        )


def bash(code, **env):
    base = {key: value for key, value in os.environ.items() if key != "GITHUB_ACTIONS"}
    return subprocess.run(
        ["bash", "-c", f'set -euo pipefail\n. "{SCRIPTS}/lib/lib_log.sh"\n{code}'],
        env={**base, **env}, capture_output=True, text=True, timeout=30,
    )


class LibLogTests(unittest.TestCase):
    def test_github_groups_are_closed_once(self):
        result = bash("title 'a b'; end; end", GITHUB_ACTIONS="true")
        self.assertEqual(result.stdout, "::group::a b\n::endgroup::\n")

    def test_a_workstation_only_gets_titles(self):
        result = bash("title a; end")
        self.assertEqual(result.stdout, "--- a\n")

    def test_a_title_closes_the_group_still_open(self):
        result = bash("title a; title b; end", GITHUB_ACTIONS="true")
        self.assertEqual(result.stdout, "::group::a\n::endgroup::\n::group::b\n::endgroup::\n")

    def test_end_without_a_group_is_silent_and_succeeds(self):
        result = bash("end", GITHUB_ACTIONS="true")
        self.assertEqual((result.returncode, result.stdout), (0, ""))


class DeployStepTests(StagingTreeCase):
    def deploy(self, **variables):
        return self.run_tree(
            "deploy/deploy_demo.sh", "v1", KUBE_CONTEXT="kind-orion", GITHUB_ACTIONS="true", **variables
        )

    def test_each_step_is_a_closed_group_in_order(self):
        result = self.deploy()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(groups(result.stdout), DEPLOY)
        self.assertEqual(result.stdout.count("::endgroup::"), len(DEPLOY))

    def test_without_recovery_only_deploy_and_delete_steps_remain(self):
        result = self.deploy(RECOVERY="0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(groups(result.stdout), DEPLOY[:3] + DEPLOY[-1:])


PREPARE = "Préparer : cluster, espaces de noms, images"
DIAGNOSTIC = "!!! Diagnostic : état du cluster après l'échec"


class StagingJobTests(StagingTreeCase):
    def job(self, **variables):
        return self.run_tree("ci/staging.sh", **{"GITHUB_ACTIONS": "true", "GITHUB_SHA": "a" * 40, **variables})

    def test_the_log_follows_the_scenario_of_the_header(self):
        result = self.job()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(groups(result.stdout), [PREPARE, *DEPLOY])
        header = (self.tree / "scripts/ci/staging.sh").read_text().split("set -euo pipefail")[0]
        for name in groups(result.stdout):
            self.assertIn(name, header)

    def test_a_failed_step_is_closed_before_the_cluster_state(self):
        self.fake_tree_script("essais/essai_replicas.sh", "exit 1")
        result = self.job()
        self.assertNotEqual(result.returncode, 0)
        before, state = result.stdout.split(DIAGNOSTIC)
        self.assertEqual(before.count("::group::"), before.count("::endgroup::"))
        self.assertNotIn("::group::", state)

    def test_a_failed_preparation_closes_its_group_without_the_cluster_state(self):
        self.fake("kubectl", 'if [ "$1 $2" = "config current-context" ]; then echo kind-orion; fi')
        result = self.job()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(result.stdout.count("::endgroup::"), 1)
        self.assertNotIn(DIAGNOSTIC, result.stdout)

    def test_the_error_message_stays_inside_the_group_of_its_step(self):
        self.fake_tree_script("essais/essai_replicas.sh", 'echo "ÉCHEC: perte du pod" >&2; exit 1')
        lines = self.run_tree("ci/staging.sh", GITHUB_ACTIONS="true", GITHUB_SHA="a" * 40, merged=True).stdout.splitlines()
        message = lines.index("ÉCHEC: perte du pod")
        self.assertTrue(lines[message - 1].startswith("::group::staging : réplicas"), lines[message - 1])
        self.assertEqual(lines[message + 1], "::endgroup::")
        self.assertEqual(lines[message + 2], DIAGNOSTIC)

    def test_on_a_workstation_the_journal_has_titles_and_no_github_command(self):
        self.fake_tree_script("essais/essai_replicas.sh", "exit 1")
        result = self.job(GITHUB_ACTIONS="")
        self.assertIn("--- Préparer : cluster, espaces de noms, images", result.stdout)
        self.assertIn(DIAGNOSTIC, result.stdout)
        self.assertEqual([line for line in result.stdout.splitlines() if line.startswith("::")], [])


class InfraCheckHeaderTests(unittest.TestCase):
    """infra-check ne se lance pas ici (Docker, Helm, Terraform) : ses titres sont lus dans le script."""

    def test_the_header_lists_every_step_in_the_order_of_the_log(self):
        text = (SCRIPTS / "ci/infra-check.sh").read_text()
        header = text.split("set -euo pipefail")[0]
        titles = re.findall(r'^\s*title "(.*)"$', text, re.MULTILINE)
        self.assertGreaterEqual(len(titles), 15)
        positions = [header.find(title) for title in titles]
        self.assertNotIn(-1, positions, [title for title, place in zip(titles, positions) if place == -1])
        self.assertEqual(positions, sorted(positions))
