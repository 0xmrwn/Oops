"""CHANGELOG.md keeps the shape the release reads: release_appcast.py, Settings and the update card all parse it."""

import re
import unittest
from pathlib import Path

CHANGELOG = Path(__file__).resolve().parent.parent / "CHANGELOG.md"
GROUPS = ["Added", "Changed", "Removed", "Fixed", "Polish", "Security"]
HEADING = re.compile(r"(\d+)\.(\d+)\.(\d+)( \(unreleased\))?")


def parse():
    """(intro, releases): lines are (number, text) with blanks dropped; releases are (heading, lines)."""
    intro, found = [], []
    for number, line in enumerate(CHANGELOG.read_text().splitlines(), 1):
        line = line.strip()
        if line.startswith("## "):
            found.append((line[3:].strip(), []))
        elif line:
            (found[-1][1] if found else intro).append((number, line))
    return intro, found


class ChangelogShapeTests(unittest.TestCase):
    def test_no_entries_outside_a_release(self):
        for number, line in parse()[0]:
            self.assertFalse(
                line.startswith(("- ", "* ", "### ")),
                f"line {number}: '{line}' is above the first '## ' heading; put it under a release",
            )

    def test_headings_are_versions_newest_first_and_only_the_first_may_be_unreleased(self):
        previous = None
        for index, (heading, _) in enumerate(parse()[1]):
            match = HEADING.fullmatch(heading)
            self.assertTrue(match, f"'## {heading}' should be 'X.Y.Z' (versions only, no dates or names)")
            self.assertTrue(index == 0 or not match.group(4), f"'## {heading}': only the newest can be unreleased")
            version = tuple(int(part) for part in match.groups()[:3])
            self.assertTrue(previous is None or version < previous, f"'## {heading}' is not older than the one above")
            previous = version

    def test_each_release_has_a_one_line_summary_then_ordered_groups_of_entries(self):
        for heading, lines in parse()[1]:
            where = f"'## {heading}'"
            self.assertTrue(lines, f"{where} is empty: add a summary line and a '### Added' (or other) group")
            number, summary = lines[0]
            self.assertFalse(
                summary.startswith(("- ", "* ", "### ")),
                f"line {number}: {where} needs a one-line summary of the release before its first group",
            )
            titles, entries = [], 0
            for number, line in lines[1:]:
                if line.startswith("### "):
                    if titles:
                        self.assertTrue(entries, f"line {number}: '### {titles[-1]}' in {where} is empty; remove it")
                    title, entries = line[4:].strip(), 0
                    self.assertIn(title, GROUPS, f"line {number}: '### {title}' should be one of {', '.join(GROUPS)}")
                    self.assertNotIn(title, titles, f"line {number}: {where} has '### {title}' twice; merge them")
                    titles.append(title)
                    self.assertEqual(
                        titles, sorted(titles, key=GROUPS.index), f"line {number}: order groups {', '.join(GROUPS)}"
                    )
                else:
                    self.assertTrue(titles, f"line {number}: {where} has '{line[:30]}' above its first '### ' group")
                    self.assertTrue(
                        line.startswith("- "),
                        f"line {number}: in {where}, only '- ' entries (one line each) go under a group",
                    )
                    entries += 1
            self.assertTrue(titles and entries, f"{where} needs at least one group with an entry")


if __name__ == "__main__":
    unittest.main()
