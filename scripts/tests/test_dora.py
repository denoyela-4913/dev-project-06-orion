"""Calculs des métriques DORA (scripts/elk/dora_collect.py), sur des données fabriquées : ni GitHub, ni Elasticsearch."""

import unittest

import _chemins  # noqa: F401 (rend les modules de scripts/ importables)
import dora_collect as dora


def deployment(at, outcome="success", commit="a", environment="staging", version=None, run_id=1, attempt=1):
    return {"environment": environment, "at": at, "commit": commit, "version": version, "outcome": outcome,
            "run_id": run_id, "attempt": attempt}


class SourcesTests(unittest.TestCase):
    def test_only_release_runs_that_finished_are_production_deployments(self):
        run = {"event": "release", "conclusion": "success", "updated_at": "2026-01-01T00:00:00Z", "head_sha": "a",
               "head_branch": "v1.0.0", "id": 7, "run_attempt": 1}
        others = [{**run, "event": "workflow_dispatch"}, {**run, "conclusion": "cancelled"}]
        self.assertEqual([d["version"] for d in dora.production_deployments([run, *others])], ["v1.0.0"])

    def test_staging_counts_each_attempt_and_ignores_skipped_jobs(self):
        jobs = [{"name": "staging", "conclusion": "failure", "completed_at": "x", "run_attempt": 1},
                {"name": "staging", "conclusion": "success", "completed_at": "y", "run_attempt": 2},
                {"name": "staging", "conclusion": "skipped", "completed_at": "z"},
                {"name": "images", "conclusion": "success", "completed_at": "z"}]
        found = dora.staging_deployments({"head_sha": "a", "id": 3}, jobs)
        self.assertEqual([(d["outcome"], d["attempt"]) for d in found], [("failure", 1), ("success", 2)])


class LeadTimeTests(unittest.TestCase):
    def test_lead_time_runs_from_authoring_to_the_first_successful_deployment(self):
        history = {("a", "b"): [("c1", "2026-01-01T00:00:00+00:00"), ("c2", "2026-01-01T01:00:00+00:00")]}
        deployments = [deployment("2026-01-01T00:00:00Z", commit="a"),
                       deployment("2026-01-01T02:00:00Z", "failure", commit="b"),
                       deployment("2026-01-01T04:00:00Z", commit="b")]
        changes = dora.changes_of(deployments, lambda base, commit: history[(base, commit)], lambda d: None)
        self.assertEqual([(c["commit"], c["lead_time_hours"]) for c in changes], [("c1", 4.0), ("c2", 3.0)])

    def test_without_a_baseline_the_first_deployment_has_no_lead_time(self):
        changes = dora.changes_of([deployment("2026-01-01T00:00:00Z")], lambda *a: self.fail("pas d'appel"),
                                  lambda d: None)
        self.assertEqual(changes, [])


class RecoveryTests(unittest.TestCase):
    def test_recovery_is_measured_from_the_first_failure_of_a_series(self):
        found = dora.recoveries([deployment("2026-01-01T00:00:00Z", "failure", run_id=1),
                                 deployment("2026-01-01T01:00:00Z", "failure", run_id=2),
                                 deployment("2026-01-01T03:00:00Z", run_id=3)])
        self.assertEqual([(r["run_id"], r["restore_time_hours"]) for r in found], [(1, 3.0)])

    def test_an_unrepaired_failure_is_not_a_recovery(self):
        self.assertEqual(dora.recoveries([deployment("2026-01-01T00:00:00Z", "failure")]), [])


class SummaryTests(unittest.TestCase):
    def test_missing_data_is_unmeasurable_and_never_zero(self):
        summary = dora.summarize("production", [], [], [], [])
        for name in ("successful_per_day", "lead_time_median_hours", "change_failure_rate",
                     "incident_restore_median_hours", "pipeline_recovery_median_hours"):
            self.assertIsNone(summary[name], name)

    def test_one_deployment_gives_no_frequency(self):
        summary = dora.summarize("staging", [deployment("2026-01-01T00:00:00Z")], [], [], [])
        self.assertIsNone(summary["successful_per_day"])
        self.assertEqual(summary["change_failure_rate"], 0.0)

    def test_a_declared_incident_fails_its_deployment_and_gives_the_restore_time(self):
        deployments = [deployment("2026-01-01T00:00:00Z", commit="a"),
                       deployment("2026-01-03T00:00:00Z", commit="b")]
        incident = {"environment": "staging", "commit": "b", "started_at": "2026-01-03T01:00:00+00:00",
                    "restored_at": "2026-01-03T03:00:00+00:00"}
        summary = dora.summarize("staging", deployments, [], [], [incident])
        self.assertEqual((summary["failed"], summary["change_failure_rate"]), (1, 0.5))
        self.assertEqual(summary["incident_restore_median_hours"], 2.0)
        self.assertEqual(summary["successful_per_day"], 1.0)

    def test_environments_are_never_mixed(self):
        summary = dora.summarize("production", [deployment("2026-01-01T00:00:00Z", "failure")], [], [], [])
        self.assertEqual(summary["deployments"], 0)

    def test_the_report_says_unmeasurable(self):
        report = {"collected_at": "t", "summary": {e: dora.summarize(e, [], [], [], []) for e in dora.ENVIRONMENTS},
                  "pipeline": {"runs": 0, "failed": 0, "median_minutes": None}}
        text = dora.markdown(report)
        self.assertIn("non mesurable", text)
        self.assertNotIn("0.0 %", text)


class DocumentTests(unittest.TestCase):
    def test_identifiers_are_stable_and_unique_and_fields_are_those_of_the_index(self):
        import json
        from pathlib import Path

        allowed = set(json.loads((Path(__file__).resolve().parents[2] / "deploy/elk/elasticsearch/index-dora.json")
                                 .read_text())["mappings"]["properties"])
        deployments = [deployment("2026-01-01T00:00:00Z", version="v1", attempt=1),
                       deployment("2026-01-01T01:00:00Z", attempt=2)]
        changes = [{"environment": "staging", "commit": "c", "at": "t", "lead_time_hours": 1, "run_id": 1}]
        restored = [{"environment": "staging", "commit": "c", "at": "t", "restore_time_hours": 1, "run_id": 1}]
        pipelines = [{"at": "t", "commit": "c", "outcome": "success", "run_id": 1, "duration_minutes": 1}]
        found = dora.documents(deployments, changes, restored, pipelines)
        self.assertEqual(len({identifier for identifier, _ in found}), len(found))
        self.assertEqual(found, dora.documents(deployments, changes, restored, pipelines))
        for _, document in found:
            self.assertLessEqual(set(document), allowed)


if __name__ == "__main__":
    unittest.main()
