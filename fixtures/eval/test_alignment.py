import unittest

from evaluation.alignment import edits, optional_capital_accent
from evaluation.judge_guards import conservative
from evaluation.records import ROOT, read_json
from evaluation.tasks import task_for
from test_pipeline import case, judgment


class AlignmentTests(unittest.TestCase):
    def test_repeated_text_does_not_trigger_a_line_break_penalty(self):
        rubric = read_json(ROOT / "rubric.json")
        for separator in ("\n", "\r\n", "\r"):
            with self.subTest(separator=separator):
                draft = f"Ça Ça va?{separator}Ca va?"
                corrected = f"Ça va ?{separator}Ça va ?"
                task = task_for(case(input=draft, expected=corrected, lang="fr"), corrected, rubric)
                original = judgment(task)
                self.assertEqual(conservative(original, task), (original, []))

    def test_offsets_and_ids_survive_empty_lines_and_mixed_breaks(self):
        draft = "🙂\r\n\nteh cat\r"
        corrected = "🙂!\r\nnew\nthe cat\rend"
        changes = edits(draft, corrected, "r")
        self.assertEqual([e["id"] for e in changes], ["r0", "r1", "r2", "r3"])
        rebuilt = draft
        for e in reversed(changes):
            self.assertEqual(draft[e["start"] : e["end"]], e["before"])
            self.assertNotRegex(e["before"] + e["after"], r"[\r\n]")
            rebuilt = rebuilt[: e["start"]] + e["after"] + rebuilt[e["end"] :]
        self.assertEqual(rebuilt, corrected)

    def test_moved_line_break_stays_visible_to_the_guard(self):
        rubric = read_json(ROOT / "rubric.json")
        draft, corrected = "Hello world\n", "Hello\nworld"
        self.assertEqual(
            [(e["before"], e["after"]) for e in edits(draft, corrected)],
            [(" ", "\n"), ("\n", "")],
        )
        task = task_for(case(input=draft, expected=draft, lang="en"), corrected, rubric)
        guarded, overrides = conservative(judgment(task), task)
        self.assertEqual(guarded["faithful"], "no")
        self.assertTrue(overrides)

    def test_changed_line_ending_stays_visible(self):
        self.assertEqual(
            edits("a\r\nb", "a\nb"),
            [{"id": "e0", "start": 1, "end": 3, "before": "\r\n", "after": "\n"}],
        )

    def test_french_spacing_in_repeated_lines_keeps_line_breaks_out_of_edits(self):
        start = "Ça va?\r\nÇa va"
        end = "?\r\nÇa va?\r\nÇa va?"
        for space in (" ", "\u00a0", "\u202f"):
            with self.subTest(space=space):
                self.assertEqual(
                    edits(start + end, start + space + end, "r"),
                    [{"id": "r0", "start": len(start), "end": len(start), "before": "", "after": space}],
                )

    def test_repeated_word_correction_stays_at_the_changed_occurrence(self):
        self.assertEqual(
            edits("Etat Etat Etat Etat", "Etat État Etat Etat"),
            [{"id": "e0", "start": 5, "end": 9, "before": "Etat", "after": "État"}],
        )

    def test_decomposed_capital_accent_is_optional_only_when_restored(self):
        for plain, accented in (("Etat", "E\u0301tat"), ("CAFE", "CAFE\u0301")):
            with self.subTest(plain=plain):
                (restored,) = edits(plain, accented)
                (removed,) = edits(accented, plain)
                self.assertTrue(optional_capital_accent(restored, "fr"))
                self.assertFalse(optional_capital_accent(removed, "fr"))
                self.assertEqual(restored["after"], accented)
