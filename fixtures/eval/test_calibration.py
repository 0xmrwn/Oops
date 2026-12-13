"""Offline calibration preparation freezes provenance, never calls a provider."""

import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from evaluation.calibration import authored_supplement, prepare_calibration, public_stress, sha, synthetic_case
from evaluation.records import ROOT, canonical, lines, load_run, read_json, write_json
from evaluation.tasks import code_judgment, collect


def source_run(root, cases=None):
    directory = root / "source"
    directory.mkdir()
    cases = cases or [
        {"id": "c", "input": "teh cat", "expected": "the cat", "origin": "synthetic", "lang": "en", "split": "dev"}
    ]
    corpus = directory / "cases.jsonl"
    corpus.write_text("".join(canonical(case) + "\n" for case in cases))
    file = "results/api--model.jsonl"
    (directory / "results").mkdir()
    (directory / file).write_text(
        "".join(
            canonical(
                {
                    "case": case["id"],
                    "attempt": 1,
                    "output": case.get("expected", "a candidate"),
                    "raw": canonical({"text": case.get("expected", "a candidate")}),
                    "verdict": "changed",
                    "lane": "api",
                    "provider": "test",
                    "model": "model",
                }
            )
            + "\n"
            for case in cases
        )
    )
    write_json(
        directory / "manifest.json",
        {
            "run": "source",
            "cases": str(corpus),
            "attempts": 1,
            "prompt": "historical-version",
            "lanes": [
                {
                    "file": file,
                    "lane": "api",
                    "provider": "test",
                    "model": "model",
                    "resolved": "model",
                    "state": "done",
                }
            ],
        },
    )
    return directory


class CalibrationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary.name)

    def tearDown(self):
        self.temporary.cleanup()

    def test_preparation_is_offline_idempotent_and_preserves_original_evidence(self):
        source = source_run(self.root)
        before = {str(path.relative_to(source)): path.read_bytes() for path in source.rglob("*") if path.is_file()}
        with (
            patch("evaluation.judges.codex", side_effect=AssertionError("inference")),
            patch("evaluation.judges.decisions", side_effect=AssertionError("inference")),
        ):
            result = prepare_calibration(source, self.root, "calibration", 30)
        self.assertFalse(result["generation_started"])
        self.assertGreater(result["authored_records"], 0)
        self.assertLessEqual(result["selected_records"], 30)
        directory = self.root / "calibration"
        experiment, manifest, cases, records = load_run(directory)
        self.assertEqual(experiment["kind"], "calibration")
        self.assertEqual(manifest["prompt"], "historical-version")
        self.assertEqual(experiment["snapshots"]["cases.jsonl"], sha(directory / "cases.jsonl"))
        self.assertEqual(next(r for r in records if r["case"] == "c")["output"], "the cat")
        self.assertIn("mixed", result["coverage"]["lang"])
        self.assertIn("fr", result["coverage"]["lang"])
        self.assertTrue(all(c["split"] == "dev" for c in cases.values()))
        self.assertEqual(read_json(directory / "provenance.json")["source_prompt_version"], "historical-version")
        self.assertTrue(prepare_calibration(source, self.root, "calibration", 30)["unchanged"])
        self.assertEqual(
            before, {str(path.relative_to(source)): path.read_bytes() for path in source.rglob("*") if path.is_file()}
        )

    def test_legacy_null_and_missing_splits_both_default_to_dev(self):
        case = {"input": "teh cat", "expected": "the cat", "origin": "synthetic"}
        source = source_run(self.root, [dict(case, id="missing"), dict(case, id="null", split=None)])
        prepare_calibration(source, self.root, "calibration", 2)
        _, _, cases, _ = load_run(self.root / "calibration")
        self.assertEqual({key: c["split"] for key, c in cases.items()}, {"missing": "dev", "null": "dev"})

    def test_unknown_private_and_held_cases_do_not_enter_a_cloud_panel(self):
        source = source_run(self.root, [{"id": "private", "input": "private", "expected": "Private"}])
        with self.assertRaisesRegex(ValueError, "marked synthetic"):
            prepare_calibration(source, self.root, "calibration", 1)
        self.assertFalse((self.root / "calibration").exists())
        case_file = source / "cases.jsonl"
        original = json.loads(case_file.read_text())
        for changes in [
            {"origin": "real"},
            {"origin": "synthetic", "split": "held"},
            {"origin": "synthetic", "split": "held-back"},
        ]:
            case_file.write_text(canonical({**original, **changes}) + "\n")
            with self.assertRaisesRegex(ValueError, "No eligible"):
                prepare_calibration(source, self.root, "calibration", 1)

    def test_authored_case_cannot_supply_a_missing_historical_reference_by_id(self):
        examples, _, _ = authored_supplement(10, {})
        clean = next(c for c in examples.values() if c["input"] == c["expected"])
        historical = {"id": clean["id"], "input": "different draft", "origin": "synthetic"}
        source = source_run(self.root, [historical])
        path = source / "results/api--model.jsonl"
        path.write_text(canonical({**read_json(path), "output": clean["input"], "raw": None}) + "\n")

        result = prepare_calibration(source, self.root, "calibration")
        _, _, cases, records = load_run(self.root / "calibration")
        self.assertEqual(result["missing_references"], 1)
        self.assertEqual(cases[clean["id"]]["input"], historical["input"])
        answers = [r for r in records if r["case"] == clean["id"]]
        self.assertEqual(len(answers), 1)
        (task,) = collect(cases, answers, read_json(ROOT / "rubric.json")).values()
        self.assertIsNone(code_judgment(task))

    def test_actions_cannot_fill_a_correction_panel(self):
        action = {"id": "a", "origin": "synthetic", "input": "some text", "action": {"starter": "Shorten"}}
        source = source_run(self.root, [action])
        with self.assertRaisesRegex(ValueError, "No eligible"):
            prepare_calibration(source, self.root, "calibration")
        self.assertFalse((self.root / "calibration").exists())

    def test_malformed_evidence_is_rejected_before_freezing(self):
        case = {"id": "c", "input": "Good", "expected": "Good", "origin": "synthetic"}
        source = source_run(self.root, [case])
        path = source / "results/api--model.jsonl"
        row = read_json(path)
        for index, (case_change, row_change) in enumerate(
            [
                ({"input": []}, {}),
                ({"expected": False}, {}),
                ({"alternatives": "Fine"}, {"output": "F"}),
                ({"alternatives": [1]}, {}),
                ({"tags": None}, {}),
                ({"tags": {"errors": None}}, {}),
                ({"family": ["f"]}, {}),
                ({"lang": ["fr"]}, {}),
                ({"length": ["s"]}, {}),
                ({}, {"output": True}),
                ({}, {"raw": {"text": "Good"}}),
                ({}, {"verdict": []}),
            ]
        ):
            with self.subTest(case=case_change, row=row_change):
                (source / "cases.jsonl").write_text(canonical({**case, **case_change}) + "\n")
                path.write_text(canonical({**row, **row_change}) + "\n")
                with self.assertRaises(ValueError):
                    prepare_calibration(source, self.root, f"panel-{index}", 1)
                self.assertFalse((self.root / f"panel-{index}").exists())

    def test_missing_cohort_labels_sort_alongside_known_labels(self):
        case = {"input": "draft", "origin": "synthetic", "lang": "en"}
        source = source_run(self.root, [dict(case, id="a"), dict(case, id="b"), dict(case, id="c", lang=None)])
        path = source / "results/api--model.jsonl"
        rows = lines(path)
        rows[0]["verdict"] = None
        path.write_text("".join(canonical(row) + "\n" for row in rows))
        result = prepare_calibration(source, self.root, "calibration", 4)
        self.assertEqual(result["coverage"]["lang"]["unknown"], 1)
        self.assertEqual(result["missing_references"], 3)

    def test_missing_lengths_use_the_eval_taxonomy(self):
        for size, length in [(79, "xs"), (299, "s"), (1199, "m"), (3999, "l"), (4000, "xl")]:
            with self.subTest(size=size):
                case = synthetic_case({"id": "c", "input": "x" * size, "origin": "synthetic"}, {})
                self.assertEqual(case["length"], length)

    def test_unmarked_public_stress_evidence_is_verified_not_inferred_from_its_id(self):
        public, _ = public_stress()
        source = source_run(self.root, [public["stress-04"]])
        result = prepare_calibration(source, self.root, "calibration", 1)
        self.assertEqual(result["coverage"]["lang"], {"fr": 1})
        self.assertEqual(result["missing_references"], 1)
        case_file = source / "cases.jsonl"
        case_file.write_text(canonical({**public["stress-04"], "input": "different private draft"}) + "\n")
        with self.assertRaisesRegex(ValueError, "marked synthetic"):
            prepare_calibration(source, self.root, "other", 1)

    def test_existing_panels_and_invalid_destinations_are_refused(self):
        source = source_run(self.root)
        for limit in (0, -1, True, 1.5):
            with self.subTest(limit=limit), self.assertRaisesRegex(ValueError, "positive integer"):
                prepare_calibration(source, self.root, "calibration", limit)
        prepare_calibration(source, self.root, "calibration", 1)
        for name in ("../escape", "source"):
            with self.assertRaises(ValueError):
                prepare_calibration(source, self.root, name, 1)
        with self.assertRaisesRegex(ValueError, "different panel"):
            prepare_calibration(source, self.root, "calibration", 2)
        with self.assertRaisesRegex(ValueError, "not another calibration"):
            prepare_calibration(self.root / "calibration", self.root, "copy", 1)


if __name__ == "__main__":
    unittest.main()
