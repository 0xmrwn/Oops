import XCTest
@testable import OopsCore

final class OfficeEditorsTests: XCTestCase {
    func testOnlyExcelIgnoresItsReadOnlyReport() {
        XCTAssertTrue(OfficeEditors.ignoresReadOnly("com.microsoft.Excel"))
        XCTAssertTrue(OfficeEditors.ignoresReadOnly("com.microsoft.excel"))
        for id in ["com.microsoft.Word", "com.microsoft.Powerpoint", "com.apple.TextEdit", nil] as [String?] {
            XCTAssertFalse(OfficeEditors.ignoresReadOnly(id), id ?? "nil")
        }
    }

    func testOnlyPowerPointsSlideAreaTakesCopyAndPaste() {
        XCTAssertTrue(OfficeEditors.editsInSlideArea("com.microsoft.Powerpoint", role: "AXScrollArea"))
        XCTAssertTrue(OfficeEditors.editsInSlideArea("com.microsoft.PowerPoint", role: "AXScrollArea"))
        XCTAssertFalse(OfficeEditors.editsInSlideArea("com.microsoft.Powerpoint", role: "AXList"))
        XCTAssertFalse(OfficeEditors.editsInSlideArea("com.microsoft.Word", role: "AXScrollArea"))
        XCTAssertFalse(OfficeEditors.editsInSlideArea(nil, role: "AXScrollArea"))
    }

    /// The pasteboard types PowerPoint 16.113 wrote for selected text in a text box, and for the box itself.
    func testTextCopiedFromATextBoxIsTextOnly() {
        let text = ["com.microsoft.PowerPoint-12.0-Internal-Theme", "com.microsoft.Art--Text-ClipFormat", "public.html", "public.rtf",
                    "public.utf8-plain-text", "com.adobe.pdf", "public.tiff", "com.apple.webarchive", "com.apple.flat-rtfd"]
        let shape = ["com.microsoft.PowerPoint-12.0-Internal-Shapes", "com.microsoft.Object-Descriptor", "com.microsoft.Art--GVML-ClipFormat",
                     "com.microsoft.image-svg-xml", "public.png", "com.adobe.pdf", "public.tiff"]
        XCTAssertTrue(OfficeEditors.copiedTextOnly(types: text))
        XCTAssertFalse(OfficeEditors.copiedTextOnly(types: shape))
        XCTAssertFalse(OfficeEditors.copiedTextOnly(types: text + ["com.microsoft.Art--GVML-ClipFormat"]))
        XCTAssertFalse(OfficeEditors.copiedTextOnly(types: ["public.html", "public.utf8-plain-text", "com.apple.flat-rtfd"]))
        XCTAssertTrue(OfficeEditors.copiedShape(types: shape))
        XCTAssertFalse(OfficeEditors.copiedShape(types: text))
    }

    func testOnlyWordPastesAFixWhole() {
        XCTAssertTrue(OfficeEditors.pastesFixWhole("com.microsoft.Word"))
        for id in ["com.microsoft.Powerpoint", "com.microsoft.Excel", "com.apple.TextEdit", nil] as [String?] {
            XCTAssertFalse(OfficeEditors.pastesFixWhole(id), id ?? "nil")
        }
    }

    func testJoinedEditsPasteTheTextBetweenThemBackUnchanged() throws {
        let before = "We shoud move the launch to friday becuase it is late.", after = "We should move the launch to Friday because it is late."
        let edits = TextEdits.between(before, after)
        XCTAssertEqual(edits.count, 3)
        let joined = try XCTUnwrap(TextEdits.joined(edits, in: before))
        XCTAssertEqual(joined.original, "shoud move the launch to friday becuase")
        XCTAssertEqual(joined.replacement, "should move the launch to Friday because")
        XCTAssertEqual((before as NSString).replacingCharacters(in: joined.range, with: joined.replacement), after)
        XCTAssertEqual(TextEdits.joined([edits[1]], in: before), edits[1])
        XCTAssertNil(TextEdits.joined([], in: before))
    }
}
