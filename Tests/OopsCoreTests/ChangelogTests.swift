import XCTest
@testable import OopsCore

final class ChangelogTests: XCTestCase {
    func testFlatLegacyFileKeepsItsEntriesInAnUntitledGroup() {
        let releases = Changelog.releases("## 0.2.0\n\n- One.\n- Two.\n\n## 0.1.0\n\n- First.\n")
        XCTAssertEqual(releases.map(\.heading), ["0.2.0", "0.1.0"])
        XCTAssertNil(releases[0].notes.summary)
        XCTAssertEqual(releases[0].notes.groups, [ChangelogGroup(title: nil, entries: ["One.", "Two."])])
        XCTAssertEqual(releases[1].notes.entryCount, 1)
    }
    func testGroupedFileHasSummaryAndTitledGroups() {
        let text = "## 0.4.0 (unreleased)\n\nOffice comes to Oops.\n\n### Added\n\n- **Word**.\n\n### Fixed\n\n- A bug.\n- Another.\n"
        let release = Changelog.releases(text)[0]
        XCTAssertEqual(release.heading, "0.4.0 (unreleased)")
        XCTAssertEqual(release.notes.summary, "Office comes to Oops.")
        XCTAssertEqual(release.notes.groups, [
            ChangelogGroup(title: "Added", entries: ["**Word**."]),
            ChangelogGroup(title: "Fixed", entries: ["A bug.", "Another."]),
        ])
        XCTAssertEqual(release.notes.entryCount, 3)
    }
    func testIntroBeforeTheFirstReleaseIsIgnored() {
        let releases = Changelog.releases("# Changelog\n\nIntro with a\n- dash entry.\n\n## 0.1.0\n\n- First.\n")
        XCTAssertEqual(releases.count, 1)
        XCTAssertNil(releases[0].notes.summary)
        XCTAssertEqual(releases[0].notes.entryCount, 1)
    }
    func testFeedNotesAcceptBothBulletsAndTrimWhitespace() {
        let notes = Changelog.notes("Summary.\n\n### Added\n  - Indented.\n* Starred.\n")
        XCTAssertEqual(notes.summary, "Summary.")
        XCTAssertEqual(notes.groups, [ChangelogGroup(title: "Added", entries: ["Indented.", "Starred."])])
    }
    func testFlatFeedNotesFromOlderReleases() {
        XCTAssertEqual(Changelog.notes("- A.\n- B.\n").groups, [ChangelogGroup(title: nil, entries: ["A.", "B."])])
        XCTAssertEqual(Changelog.notes(""), ChangelogNotes(summary: nil, groups: []))
    }
}
