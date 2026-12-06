import XCTest
@testable import OopsCore

final class GeckoChecksTests: XCTestCase {
    func testGapCopyMatchingTheSpanProvesNothingHides() {
        XCTAssertEqual(GapCopy.read("part. then fix teh", expected: "part. then fix teh"), .matches)
    }

    func testGapCopyWithAnExtraBreakIsAHiddenEmptyLine() {
        XCTAssertEqual(GapCopy.read(".\n\nteh", expected: ".\nteh"), .otherBreaks)
        XCTAssertEqual(GapCopy.read(".\nteh", expected: ". teh"), .otherBreaks)
    }

    func testGapCopyOfOtherTextOrNothingIsUnverified() {
        // A shadow root or frame in Gecko keeps its own selection, so ⌘C copies that instead.
        XCTAssertEqual(GapCopy.read("whole other selection", expected: ". teh"), .unverified)
        XCTAssertEqual(GapCopy.read("", expected: ". teh"), .unverified)
        XCTAssertEqual(GapCopy.read(nil, expected: ". teh"), .unverified)
        // Whitespace inside the edit isn't the gap before it.
        XCTAssertEqual(GapCopy.read(". te h", expected: ". teh"), .unverified)
        XCTAssertEqual(GapCopy.read(".\nfix  teh", expected: ". fix teh"), .unverified)
    }

    func testCutIsFoundByItsShortcut() {
        let items: [(key: String?, modifiers: Int?)] = [("Z", 0), ("Z", 1), (nil, nil), ("X", 1), ("x", 0), ("C", 0)]
        XCTAssertEqual(GeckoEditMenu.cutIndex(items), 4)
        XCTAssertNil(GeckoEditMenu.cutIndex([("C", 0), ("V", 0)]))
    }

    func testZenRejectsStaleOrUnboundMenuEvidence() {
        XCTAssertEqual(GeckoEditMenu.zenEditability(opened: false, closed: true, sameTarget: true, enabled: true, hasSelection: true), .unknown)
        XCTAssertEqual(GeckoEditMenu.zenEditability(opened: true, closed: false, sameTarget: true, enabled: true, hasSelection: true), .unknown)
        XCTAssertEqual(GeckoEditMenu.zenEditability(opened: true, closed: true, sameTarget: false, enabled: true, hasSelection: true), .unknown)
        XCTAssertEqual(GeckoEditMenu.zenEditability(opened: true, closed: true, sameTarget: true, enabled: nil, hasSelection: true), .unknown)
    }

    func testZenUsesCutForSelectionAndPasteForCaret() {
        XCTAssertEqual(GeckoEditMenu.commandIndex([("V", 1), ("v", 0)], key: "V"), 1)
        XCTAssertEqual(GeckoEditMenu.zenEditability(opened: true, closed: true, sameTarget: true, enabled: false, hasSelection: true), .readOnly)
        XCTAssertEqual(GeckoEditMenu.zenEditability(opened: true, closed: true, sameTarget: true, enabled: true, hasSelection: true), .editable)
        XCTAssertEqual(GeckoEditMenu.zenEditability(opened: true, closed: true, sameTarget: true, enabled: false, hasSelection: false), .unknown)
        XCTAssertEqual(GeckoEditMenu.zenEditability(opened: true, closed: true, sameTarget: true, enabled: true, hasSelection: false), .editable)
    }

    func testReadOnlyNeedsASelectionAndCutOff() {
        XCTAssertTrue(GeckoEditMenu.readOnly(cutEnabled: false, selectedLength: 12))
        XCTAssertFalse(GeckoEditMenu.readOnly(cutEnabled: true, selectedLength: 12))
        XCTAssertFalse(GeckoEditMenu.readOnly(cutEnabled: false, selectedLength: 0))
        XCTAssertFalse(GeckoEditMenu.readOnly(cutEnabled: nil, selectedLength: 12))
    }
}
