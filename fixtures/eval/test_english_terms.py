import unittest

from evaluation.english_terms import preservation, reviewed_terms


def french_case(text, *terms):
    return {"id": "fr-test", "lang": "fr", "input": text, "expected": text, "tags": {"english_terms": list(terms)}}


class EnglishTermTests(unittest.TestCase):
    def test_accents_do_not_create_word_boundaries(self):
        terms = reviewed_terms(french_case("Le change est prêt.", "change"))
        for word in ("échange", "e\u0301change", "changé", "change\u0301"):
            with self.subTest(word=word):
                self.assertEqual(preservation(terms, word), {"preserved": 0, "changed": 1, "unavailable": 0})

    def test_only_standalone_occurrences_require_preservation(self):
        case = french_case("Un e\u0301change a change\u0301 le change.", "change")
        case["expected"] = "Un échange a changé le change."
        terms = reviewed_terms(case)
        self.assertEqual(preservation(terms, None)["unavailable"], 1)

        case["alternatives"] = ["Un e\u0301change a eu lieu."]
        with self.assertRaisesRegex(ValueError, "survive in its references"):
            reviewed_terms(case)

    def test_verbatim_compound_and_phrase_after_elision(self):
        terms = reviewed_terms(french_case("L'end-to-end et la code review.", "end-to-end", "code review"))
        self.assertEqual(preservation(terms, "L’end-to-end et la code review !")["preserved"], 2)
        self.assertEqual(preservation(terms, "L’end to end et les code reviews.")["changed"], 2)
        self.assertEqual(preservation(terms, "L’End-to-end et la code review2.")["changed"], 2)
