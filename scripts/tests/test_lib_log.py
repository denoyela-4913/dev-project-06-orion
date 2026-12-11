"""Journal des jobs : scripts/lib/lib_log.sh (étapes, ✓/✗, annotations, récapitulatif, tableau du résumé du job)."""

import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent
ANONYMOUS = ("GITHUB_ACTIONS", "GITHUB_STEP_SUMMARY", "GITHUB_JOB", "LOG_RECAP_FILE", "LOG_RECAP_OWNER")


class LibLogCase(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = Path(directory.name)

    def script(self, name, body):
        path = self.dir / name
        path.write_text(f'#!/usr/bin/env bash\nset -euo pipefail\n. "{SCRIPTS}/lib/lib_log.sh"\n{body}\n')
        path.chmod(0o755)
        return path

    def run_body(self, body, github=False, **variables):
        env = {key: value for key, value in os.environ.items() if key not in ANONYMOUS}
        if github:
            env["GITHUB_ACTIONS"] = "true"
        env.update(variables)
        return subprocess.run([str(self.script("main.sh", body))], env=env, capture_output=True, text=True, timeout=30)

    @staticmethod
    def lines(result):
        return result.stdout.splitlines()


class StepTests(LibLogCase):
    def test_a_step_is_a_group_followed_by_its_check_line(self):
        lines = self.lines(self.run_body("title 'a b'; end", github=True))
        self.assertEqual(lines[:2], ["::group::a b", "::endgroup::"])
        self.assertRegex(lines[2], r"^✓ a b \(\d+ s\)$")

    def test_a_title_closes_the_step_still_open(self):
        lines = self.lines(self.run_body("title a; title b; end", github=True))
        self.assertEqual(lines[0], "::group::a")
        self.assertEqual(lines[1], "::endgroup::")
        self.assertTrue(lines[2].startswith("✓ a "))
        self.assertEqual(lines[3], "::group::b")

    def test_a_workstation_gets_titles_and_check_lines_but_no_github_command(self):
        lines = self.lines(self.run_body("title a; end"))
        self.assertEqual(lines[0], "--- a")
        self.assertRegex(lines[1], r"^✓ a \(\d+ s\)$")
        self.assertEqual([line for line in lines if line.startswith("::")], [])

    def test_end_without_a_step_is_silent_and_succeeds(self):
        result = self.run_body("end; end", github=True)
        self.assertEqual((result.returncode, result.stdout), (0, ""))

    def test_end_ko_marks_the_step_failed_and_the_script_goes_on(self):
        result = self.run_body("title a; end_ko; echo after", github=True)
        self.assertEqual(result.returncode, 0)
        self.assertRegex(result.stdout, r"✗ a \(\d+ s\)\n::error title=a::.*\nafter\n")

    def test_durations_are_written_in_seconds_then_minutes(self):
        result = self.run_body("log_duration 5; log_duration 125; log_duration 120")
        self.assertEqual(self.lines(result), ["5 s", "2 min 5 s", "2 min"])


class FailureTests(LibLogCase):
    def test_a_failing_command_closes_its_step_as_failed_and_annotates_it(self):
        result = self.run_body("title 'staging : réseau, base'; false", github=True)
        self.assertEqual(result.returncode, 1)
        lines = self.lines(result)
        self.assertEqual(lines[1], "::endgroup::")
        self.assertRegex(lines[2], r"^✗ staging : réseau, base \(\d+ s\)$")
        # Dans une propriété de commande GitHub, « : » et « , » sont écrits %3A et %2C.
        self.assertRegex(lines[3], r"^::error title=staging %3A réseau%2C base::")

    def test_a_workstation_failure_has_no_github_command(self):
        result = self.run_body("title a; false")
        self.assertEqual(result.returncode, 1)
        self.assertIn("✗ a", result.stdout)
        self.assertEqual([line for line in self.lines(result) if line.startswith("::")], [])

    def test_a_script_with_its_own_trap_closes_the_step_through_log_finish(self):
        body = 'title a\nmine() { local status=$?; log_finish "$status"; echo "nettoyage"; }\ntrap mine EXIT\nfalse'
        result = self.run_body(body, github=True)
        self.assertEqual(result.returncode, 1)
        self.assertRegex(result.stdout, r"::endgroup::\n✗ a \(\d+ s\)\n::error[^\n]*\nnettoyage\n$")

    def test_log_finish_twice_prints_one_recap(self):
        body = "title a; end; title b; end; log_finish 0; log_finish 0"
        self.assertEqual(self.run_body(body).stdout.count("Récapitulatif"), 1)


class RecapTests(LibLogCase):
    def test_two_steps_give_a_recap_with_a_total(self):
        result = self.run_body("title a; end; title 'b c'; end")
        tail = self.lines(result)[-4:]
        self.assertRegex(tail[0], r"^===== Récapitulatif : main =====$")
        self.assertRegex(tail[1], r"^✓ a \(\d+ s\)$")
        self.assertRegex(tail[2], r"^✓ b c \(\d+ s\)$")
        self.assertRegex(tail[3], r"^Total : \d+ s$")

    def test_a_single_step_needs_no_recap(self):
        self.assertNotIn("Récapitulatif", self.run_body("title a; end").stdout)

    def test_the_job_summary_receives_a_markdown_table(self):
        summary = self.dir / "summary.md"
        self.run_body("title a; end; title 'b|c'; false || true; end_ko", github=True,
                      GITHUB_STEP_SUMMARY=str(summary), GITHUB_JOB="staging")
        text = summary.read_text()
        self.assertIn("### staging", text)
        self.assertRegex(text, r"\| ✅ \| a \| \d+ s \|")
        self.assertRegex(text, r"\| ❌ \| b\\\|c \| \d+ s \|")

    def test_steps_of_child_processes_join_the_recap_of_the_parent_once(self):
        child = self.script("child.sh", "title enfant; end")
        result = self.run_body(f"title parent; end; {child}; title fin; end")
        self.assertEqual(result.stdout.count("Récapitulatif"), 1)
        recap = result.stdout.split("Récapitulatif")[1]
        positions = [recap.find(name) for name in ("parent", "enfant", "fin")]
        self.assertEqual(positions, sorted(positions))
        self.assertNotIn(-1, positions)

    def test_a_failing_child_is_marked_failed_in_the_recap_of_the_parent(self):
        child = self.script("child.sh", "title ok; end; title casse; false")
        result = self.run_body(f"title parent; end; {child}", github=True)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout.count("::error"), 1)
        recap = result.stdout.split("Récapitulatif")[1]
        self.assertRegex(recap, r"✓ parent[^\n]*\n✓ ok[^\n]*\n✗ casse")


class HelpersTests(LibLogCase):
    def test_fail_prints_on_stderr_and_stops(self):
        result = self.run_body("fail 'pas bon'; echo jamais")
        self.assertEqual((result.returncode, result.stderr, result.stdout), (1, "ÉCHEC: pas bon\n", ""))

    def test_pass_and_diagnostic_print_one_line(self):
        result = self.run_body("pass 'ça va'; diagnostic 'état du cluster'")
        self.assertEqual(self.lines(result), ["OK: ça va", "!!! Diagnostic : état du cluster"])


if __name__ == "__main__":
    unittest.main()
