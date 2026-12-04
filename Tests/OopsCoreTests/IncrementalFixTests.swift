import Foundation
@testable import OopsCore
import Testing

struct IncrementalFixTests {
    private func capture(_ text: String, selection: NSRange = .init(location: 0, length: 0)) throws -> TextTransaction {
        try TextTransaction(value: text, selection: selection, maximumSourceLength: .max)
    }

    @Test func `scoped append`() throws {
        let head = "Café 👩🏽‍💻 finished."
        let draft = head + " teh next sentence."
        let caret = NSRange(location: draft.utf16.count, length: 0)
        let scoped = try #require(capture(draft, selection: caret).incremental(after: head, protectedThrough: 0))
        #expect(scoped.source == " teh next sentence.")
        #expect(scoped.prefix == head)
        #expect(scoped.selection == caret)
        #expect(scoped.canApply(value: draft, selection: caret))
        let fixed = try scoped.validatedReplacement(" the next sentence.")
        #expect(fixed == head + " the next sentence.")
        for (from, to) in [(draft, fixed), (fixed, draft)] {
            let edits = try scoped.incrementalEdits(from: from, to: to)
            #expect(edits.allSatisfy { $0.location >= head.utf16.count })
            #expect(CorrectionPolicy.applying(edits, to: from) == to)
        }
    }

    @Test func `incomplete sentence`() throws {
        let head = "First sentence. The price is 1."
        let tx = try capture(head + "25 today.")
        #expect(tx.incremental(after: head, protectedThrough: 0)?.source == "The price is 1.25 today.")
        #expect(try capture("Ask Dr. Smith today.").incremental(after: "Ask Dr.", protectedThrough: 0) == nil)
        #expect(try capture("List item\nSecond item").incremental(after: "List item", protectedThrough: 0)?.source == "\nSecond item")
        #expect(try capture("This was unfinished").incremental(after: "This was", protectedThrough: 0) == nil)
        // A mention or Markdown after a period still starts a new sentence.
        #expect(try capture("The report is private. @alice is writing more").incremental(after: "The report is private. @alice is writing",
                                                                                         protectedThrough: 0)?.source == "@alice is writing more")
        #expect(try capture("Done. **new work** here").incremental(after: "Done. **new work**", protectedThrough: 0)?.source == "**new work** here")
    }

    @Test func `exact match and selection`() throws {
        let head = "Café is ready."
        for draft in ["Cafe\u{301} is ready. More", "Café is ready!", "Café\u{A0}is ready. More", head, "Café is"] {
            #expect(try capture(draft).incremental(after: head, protectedThrough: 0) == nil)
        }
        let selected = try capture(head + " More", selection: NSRange(location: 0, length: 4))
        #expect(selected.incremental(after: head, protectedThrough: 0) == nil)
        #expect(try capture("Hello. e\u{301}clair").incremental(after: "Hello. e", protectedThrough: 0) == nil)
    }

    @Test func `bounded request in long draft`() throws {
        let head = String(repeating: "A completed sentence. ", count: 800)
        let tx = try capture(head + "Fix tihs.")
        #expect(throws: CorrectionError.self) { try tx.checkSourceLength() }
        let scoped = try #require(tx.incremental(after: head, protectedThrough: 0))
        try scoped.checkSourceLength()
        #expect(scoped.source == "Fix tihs.")
        let tooLong = try #require(capture(head + String(repeating: "x", count: 16_001)).incremental(after: head, protectedThrough: 0))
        #expect(throws: CorrectionError.self) { try tooLong.checkSourceLength() }
    }

    @Test func `previously protected text stays private across presses`() throws {
        let head = "Accepted. the next phrase"
        let tx = try capture(head + " continues here")
        #expect(tx.incremental(after: head, protectedThrough: 0)?.source == "the next phrase continues here")
        let cut = "Accepted.".utf16.count
        let scoped = try #require(tx.incremental(after: head, protectedThrough: cut))
        #expect(scoped.range.location >= cut)
        #expect(scoped.source.trimmingCharacters(in: .whitespaces) == "the next phrase continues here")
    }
}
