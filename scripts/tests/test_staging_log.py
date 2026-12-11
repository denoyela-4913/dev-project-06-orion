"""Titres repliables des journaux : lib_log.sh, et les étapes du job `staging`."""

import os
import subprocess
import unittest

from test_shell_scripts import SCRIPTS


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

    def test_end_without_a_group_is_silent_and_succeeds(self):
        result = bash("end", GITHUB_ACTIONS="true")
        self.assertEqual((result.returncode, result.stdout), (0, ""))
