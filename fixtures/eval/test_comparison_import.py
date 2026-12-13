"""Import completed editor observations into synthetic frozen runs."""

import hashlib
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from evaluation.comparison import ROLES, VERSION
from evaluation.comparison_import import import_lane
from evaluation.records import canonical, digest, load_run, read_json, write_json


class ComparisonImportTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.results = self.root / "results"
        self.results.mkdir()
        self.role = "proofread"
        self.lanes = {role: f"results/{role}.jsonl" for role in ROLES}
        self.destination = self.root / self.lanes[self.role]
        self.manifest = self.root / "manifest.json"
        write_json(self.manifest, {"run": "demo", "attempts": 1, "lanes": []})
        self.cases = self.root / "cases.jsonl"
        self.cases.write_text('{"id":"a"}\n{"id":"b"}\n')
        self.source = self.root / "observations.jsonl"
        self.freeze()

    def freeze(self, **changes):
        plan = {"protocol": VERSION, "purpose": "fixture", "lanes": self.lanes}
        write_json(self.root / "config.json", {"comparison": plan})
        snapshots = {
            p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in (self.cases, self.root / "config.json")
        }
        experiment = {"schema_version": 2, "attempts": 1, "snapshots": snapshots, **changes}
        write_json(self.root / "experiment.json", experiment)
        fields = {"role": self.role, "experiment": digest(experiment), "model": "build-1"}
        self.rows = [
            dict(fields, case="b", output=None, error="timeout"),
            dict(fields, case="a", output="fixed", error=None),
        ]

    def attach(self, rows=None, tail=""):
        self.source.write_text("\n".join(map(canonical, self.rows if rows is None else rows)) + tail)
        return import_lane(self.root, self.role, self.source)

    def assert_rejected(self, **kwargs):
        before = self.manifest.read_bytes()
        with self.assertRaises(ValueError):
            self.attach(**kwargs)
        self.assertEqual(self.manifest.read_bytes(), before)
        self.assertEqual(list(self.results.iterdir()), [])

    def test_requires_exactly_one_complete_observation_per_case(self):
        failure, success = self.rows
        for rows in ([success], [failure, success, success], [failure, dict(success, case="other")]):
            with self.subTest(rows=rows):
                self.assert_rejected(rows=rows)
        self.assert_rejected(tail='\n{"case":"a",')

    def test_rejects_truncated_frozen_case_even_with_matching_snapshot_hash(self):
        self.cases.write_text(self.cases.read_text() + '{"id":"c"')
        self.freeze()
        self.assert_rejected()

    def test_rejects_conflicting_identity_and_unreadable_result_fields_before_publishing(self):
        failure, success = self.rows
        for changes in (
            {"run": "another-run"},
            {"attempt": 2},
            {"attempt": True},
            {"lane": "api"},
            {"provider": "luna"},
            {"file": "results/luna.jsonl"},
            {"verdict": "invalid"},
            {"raw": {"text": "fixed"}},
            {"checks": None},
        ):
            with self.subTest(changes=changes):
                self.assert_rejected(rows=[failure, {**success, **changes}])

    def test_rejects_calibration_experiment(self):
        self.freeze(kind="calibration")
        self.assert_rejected()

    def test_refuses_file_owned_under_another_spelling(self):
        alias = "results/./proofread.jsonl"
        write_json(self.manifest, {"attempts": 1, "lanes": [{"file": alias}]})
        self.assert_rejected()
        write_json(self.manifest, {"attempts": 1, "lanes": []})
        self.lanes["luna"] = alias
        self.freeze()
        self.assert_rejected()

    def test_replay_refuses_a_hard_link_to_a_registered_lane(self):
        self.attach()
        alias = "results/alias.jsonl"
        os.link(self.destination, self.root / alias)
        manifest = read_json(self.manifest)
        manifest["lanes"][0]["file"] = alias
        write_json(self.manifest, manifest)
        before = self.manifest.read_bytes()
        with self.assertRaisesRegex(ValueError, "already owns"):
            self.attach()
        self.assertEqual(self.manifest.read_bytes(), before)
        _, _, _, rows = load_run(self.root)
        self.assertEqual(len(rows), 2)

    def test_manifest_failure_rolls_back_only_new_results(self):
        before = self.manifest.read_bytes()
        with patch("evaluation.comparison_import.write_json", side_effect=OSError("disk full")):
            with self.assertRaises(OSError):
                self.attach()
        self.assertEqual(self.manifest.read_bytes(), before)
        self.assertEqual(list(self.results.iterdir()), [])
        self.attach()
        saved = self.destination.read_bytes()
        self.manifest.write_bytes(before)
        with patch("evaluation.comparison_import.write_json", side_effect=OSError("disk full")):
            with self.assertRaises(OSError):
                self.attach()
        self.assertEqual(self.destination.read_bytes(), saved)
        self.attach()
        self.assertEqual(len(read_json(self.manifest)["lanes"]), 1)

    def test_import_never_uses_the_source_as_a_temporary_file(self):
        self.source = self.destination.with_suffix(".import.tmp")
        self.assertEqual(self.attach(), {"role": self.role, "records": 2})
        self.assertEqual(self.source.read_text(), "\n".join(map(canonical, self.rows)))

    def test_replay_cannot_change_or_replace_registered_evidence(self):
        self.rows[1].update(run="demo", attempt=1, raw=canonical({"text": "fixed"}), checks={"protected_kept": True})
        self.attach()
        saved = self.destination.read_bytes()
        self.rows.reverse()
        self.attach()
        _, manifest, _, rows = load_run(self.root)
        self.assertEqual(len(manifest["lanes"]), 1)
        self.assertEqual([(r["case"], r["verdict"]) for r in rows], [("a", "unscored"), ("b", "error")])
        self.rows[0]["output"] = "changed"
        with self.assertRaisesRegex(ValueError, "differ"):
            self.attach()
        self.assertEqual(self.destination.read_bytes(), saved)
        self.destination.unlink()
        self.assert_rejected()
