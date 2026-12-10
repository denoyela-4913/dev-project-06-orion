"""Scripts d'aide AWS (scripts/aws/) : essayés avec un faux programme `aws`, sans compte ni réseau."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

AWS_DIR = Path(__file__).resolve().parent.parent / "aws"
FAKE = """#!/bin/sh
echo "$*" >> "$CALLS"
case "$1 $2" in
  "configure export-credentials")
    [ -n "$EXPORT_FAILS" ] && exit 255
    echo "export AWS_ACCESS_KEY_ID=nouvelle"; echo "export AWS_SESSION_TOKEN=jeton-secret" ;;
esac
"""


class AwsScripts(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.calls = Path(directory.name) / "calls"
        tool = Path(directory.name) / "aws"
        tool.write_text(FAKE)
        tool.chmod(0o755)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("AWS_")}
        self.env.update(PATH=f"{directory.name}{os.pathsep}{self.env['PATH']}", CALLS=str(self.calls))

    def bash(self, script, **extra):
        return subprocess.run(["bash", "-c", script], env={**self.env, **extra}, capture_output=True, text=True,
                              timeout=30, check=False)

    def logged(self):
        return self.calls.read_text() if self.calls.exists() else ""

    def test_sourcing_sets_the_variables_without_printing_them(self):
        result = self.bash(f'export AWS_ACCESS_KEY_ID=perimee; source {AWS_DIR}/env_credentials.sh; '
                           'echo "cle=$AWS_ACCESS_KEY_ID options=$-"')
        self.assertIn("cle=nouvelle", result.stdout)
        self.assertNotIn("jeton-secret", result.stdout + result.stderr)
        self.assertNotIn("login", self.logged())
        # Rien ne doit rester actif dans le terminal qui source : ni `set -e` ni `set -u`.
        options = result.stdout.split("options=")[1].strip()
        self.assertNotIn("e", options)
        self.assertNotIn("u", options)

    def test_login_is_run_only_on_request(self):
        self.bash(f"source {AWS_DIR}/env_credentials.sh login")
        self.assertEqual(self.logged().splitlines()[0], "login")

    def test_a_failed_export_keeps_the_shell_alive(self):
        result = self.bash(f'source {AWS_DIR}/env_credentials.sh; echo "code=$? vivant"', EXPORT_FAILS="1")
        self.assertIn("code=1 vivant", result.stdout)

    def test_running_the_sourced_script_is_refused(self):
        result = self.bash(f"bash {AWS_DIR}/env_credentials.sh")
        self.assertEqual(result.returncode, 1)
        self.assertIn("source", result.stderr)
        self.assertEqual(self.logged(), "")

    def test_instances_are_listed_by_state(self):
        self.assertEqual(self.bash(f"{AWS_DIR}/list_instances.sh").returncode, 0)
        self.assertIn("Name=instance-state-name,Values=running", self.logged())
        self.calls.unlink()
        self.assertEqual(self.bash(f"{AWS_DIR}/list_instances.sh all").returncode, 0)
        self.assertNotIn("instance-state-name", self.logged())

    def test_bad_arguments_exit_2_before_calling_aws(self):
        for command in ("list_instances.sh nimporte", "diag_env.sh x", "get_ubuntu_ami.sh x", "show_region.sh x",
                        "list_free_tier_types.sh x"):
            with self.subTest(command=command):
                self.assertEqual(self.bash(f"{AWS_DIR}/{command}").returncode, 2)
        self.assertEqual(self.logged(), "")


if __name__ == "__main__":
    unittest.main()
