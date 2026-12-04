import XCTest
@testable import OopsCore

final class RTFEditTests: XCTestCase {
    /// Word's copy of part of a paragraph, its header cut down: runs split mid-word by a highlight, a size and a font.
    private let word = #"""
    {\rtf1\ansi\ansicpg1252\uc1\deff0{\fonttbl{\f0\froman\fcharset0 Times New Roman;}{\f2\fmodern\fcharset0 Courier New;}}
    {\colortbl;\red0\green0\blue0;\red203\green0\blue0;}{\stylesheet{\ql \f31506\fs24 \snext0 Normal;}}{\*\rsidtbl \rsid1801781}
    {\*\pnseclvl7\pnlcrm\pnstart1\pnindent720\pnhang {\pntxtb (}{\pntxta )}}\pard\plain \ltrpar
    \ql \li0\ri0\sa160 \rtlch\fcs1 \af31507\afs24 \ltrch\fcs0 \f31506\fs24\lang1033 {
    \rtlch\fcs1 \af31507 \ltrch\fcs0 \insrsid14906680 shoud move the }{\rtlch\fcs1 \af31507 \ltrch\fcs0 \b\insrsid14906680 launch date}{\rtlch\fcs1 \af31507 \ltrch\fcs0 \insrsid14906680
     is late, and t}{\rtlch\fcs1 \af31507 \ltrch\fcs0 \highlight7\insrsid14906680 he bud}{\rtlch\fcs1 \af31507 \ltrch\fcs0 \insrsid14906680 jet }{\rtlch\fcs1 \af2 \ltrch\fcs0 \f2\insrsid14906680 is qua}{\insrsid14906680 ter}
    {\*\themedata 504b0304}}
    """#
    private let text = "shoud move the launch date is late, and the budjet is quater"

    private func apply(_ changes: [TextChange], to rtf: String, text: String) -> String? {
        RTFEdit.applying(changes, to: Data(rtf.utf8), text: text).map { String(decoding: $0, as: UTF8.self) }
    }

    func testFixesLandInsideTheRunsTheyChange() throws {
        let after = "should move the launch date is late, and the budget is quarter"
        let edits = TextEdits.between(text, after)
        let edited = try XCTUnwrap(apply(edits, to: word, text: text))
        // Only the changed letters move: the highlight still covers "he bud", the new "g" sits in the plain run.
        XCTAssertTrue(edited.contains(#"\insrsid14906680 should move the }"#))
        XCTAssertTrue(edited.contains(#"\highlight7\insrsid14906680 he bud}"#))
        XCTAssertTrue(edited.contains(#"\insrsid14906680 get }"#))
        XCTAssertTrue(edited.contains(#"\f2\insrsid14906680 is quar}{\insrsid14906680 ter}"#))
        let attributed = try XCTUnwrap(NSAttributedString(rtf: Data(edited.utf8), documentAttributes: nil))
        XCTAssertEqual(attributed.string, after)
    }

    func testRefusesTextThatDoesNotMatchTheCopy() {
        XCTAssertNil(apply([], to: word, text: text + "x"))
    }

    func testRefusesLinksAndPictures() {
        let link = #"{\rtf1\ansi {\field{\*\fldinst HYPERLINK "https://example.com"}{\fldrslt teh link}} rest}"#
        XCTAssertNil(apply([TextChange(location: 0, original: "teh", replacement: "the")], to: link, text: "teh link rest"))
        let picture = #"{\rtf1\ansi teh {\pict\pngblip 89504e47} end}"#
        XCTAssertNil(apply([], to: picture, text: "teh  end"))
    }

    func testReadsAndWritesEscapesAndUnicode() throws {
        let rtf = #"{\rtf1\ansi\uc1 caf\'e9 na\u239?ve \{x\} \u-10179\'3f\u-8704\'3f ok}"#
        let text = "café naïve {x} \u{1F600} ok"
        let edited = try XCTUnwrap(apply([TextChange(location: 0, original: "café", replacement: "Café—")], to: rtf, text: text))
        let u = "\\" + "u"
        XCTAssertTrue(edited.hasPrefix(#"{\rtf1\ansi\uc1 Caf"# + "\(u)233?\(u)8212? na"), edited)
        let attributed = try XCTUnwrap(NSAttributedString(rtf: Data(edited.utf8), documentAttributes: nil))
        XCTAssertEqual(attributed.string, "Café— naïve {x} \u{1F600} ok")
    }

    func testFallbackCountFollowsTheGroup() {
        XCTAssertEqual(String(decoding: RTFEdit.escaped("é{", uc: 0), as: UTF8.self), #"\u233 \{"#)
        XCTAssertEqual(String(decoding: RTFEdit.escaped("é", uc: 2), as: UTF8.self), #"\u233??"#)
    }

    func testNarrowingKeepsSharedLettersAndWholeSurrogatePairs() {
        XCTAssertEqual(RTFEdit.narrowed(TextChange(location: 4, original: "budjet", replacement: "budget")),
                       TextChange(location: 7, original: "j", replacement: "g"))
        XCTAssertEqual(RTFEdit.narrowed(TextChange(location: 0, original: "a\u{1F600}", replacement: "a\u{1F601}")),
                       TextChange(location: 1, original: "\u{1F600}", replacement: "\u{1F601}"))
        XCTAssertEqual(RTFEdit.narrowed(TextChange(location: 0, original: "smal", replacement: "small")),
                       TextChange(location: 4, original: "", replacement: "l"))
    }

    func testSplicesKeepControlWordsWhole() throws {
        let bs = "\\"
        // Replacing the é that ended `\b` must not glue the next letter onto it.
        let rtf = "{" + bs + "rtf1" + bs + "ansi {" + bs + "b" + bs + "'e9lan} " + bs + "i" + bs + "'e9t" + bs + "'e9}"
        let edited = try XCTUnwrap(apply([TextChange(location: 0, original: "élan", replacement: "Elan"),
                                          TextChange(location: 5, original: "été", replacement: "t")], to: rtf, text: "élan été"))
        let attributed = try XCTUnwrap(NSAttributedString(rtf: Data(edited.utf8), documentAttributes: nil))
        XCTAssertEqual(attributed.string, "Elan t")
        XCTAssertTrue(edited.contains(bs + "b Elan"), edited)
    }

    func testInsertsBeforeTheFirstCharacter() throws {
        let rtf = #"{\rtf1\ansi {\b hould} go}"#
        let edited = try XCTUnwrap(apply([TextChange(location: 0, original: "hould", replacement: "should")], to: rtf, text: "hould go"))
        XCTAssertEqual(edited, #"{\rtf1\ansi {\b should} go}"#)
    }

    func testRefusesBytesOutsideSevenBitRTF() {
        XCTAssertNil(RTFEdit.applying([], to: Data([0x7B, 0x5C, 0x72, 0x74, 0x66, 0x31, 0x20, 0xE9, 0x7D]), text: "\u{E9}"))
    }
}
