import AppKit
@testable import Oops
import OopsCore
import Testing

struct CheckedDraftTests {
    var field: AXUIElement { AXUIElementCreateApplication(getpid()) }
    var window: AXUIElement { AXUIElementCreateSystemWide() }

    private func snapshot(_ text: String) throws -> EditorSnapshot {
        try EditorSnapshot(element: field, pid: getpid(), hostPID: nil, appName: "Fixture", bundleID: nil, owner: "Fixture",
                           appVersion: nil, role: "AXTextArea", subrole: nil,
                           transaction: TextTransaction(value: text, selection: .init(location: 0, length: 0)),
                           geometry: .init(element: nil), webContent: true, page: "https://example.invalid/draft", window: window)
    }

    @Test func `checked field and request identity`() throws {
        let start = ContinuousClock.now
        let first = try snapshot("This is done.")
        let record = try #require(CheckedDraft(first, captured: first.transaction.before, text: first.transaction.before, revision: 1, promptVersion: "a", now: start))
        var next = try snapshot("This is done. More.")
        #expect(record.matches(next, revision: 1, promptVersion: "a", now: start))
        #expect(!record.matches(next, revision: 2, promptVersion: "a"))
        #expect(!record.matches(next, revision: 1, promptVersion: "b"))
        #expect(!record.matches(next, revision: 1, promptVersion: "a", now: start + .seconds(300)))
        next.strategy = .markers
        #expect(!record.matches(next, revision: 1, promptVersion: "a"))
        next.strategy = .value; next.window = field
        #expect(!record.matches(next, revision: 1, promptVersion: "a"))
        next.window = window; next.element = window
        #expect(!record.matches(next, revision: 1, promptVersion: "a"))
        next.element = field; next.page = "https://example.invalid/another"
        #expect(!record.matches(next, revision: 1, promptVersion: "a"))
    }

    @Test func `rebasing a paste cannot certify text the model never saw`() throws {
        let captured = try snapshot("Fine. Fix teh typo.")
        let rebased = try snapshot("Fjne. Fix teh typo.")
        #expect(CheckedDraft(rebased, captured: captured.transaction.before, text: "Fjne. Fix the typo.", revision: 1, promptVersion: "a") == nil)
    }

    @Test func `uncertain captures cannot seed memory`() throws {
        var field = try snapshot("Already clear.")
        field.transaction = try TextTransaction(value: field.transaction.before, selection: .init(location: 0, length: 7))
        #expect(CheckedDraft(field, captured: field.transaction.before, text: "Already clear.", revision: 1, promptVersion: "a") == nil)
        for strategy in [CaptureStrategy.copy, .value] {
            field = try snapshot("שלום world.")
            field.strategy = strategy
            #expect(CheckedDraft(field, captured: field.transaction.before, text: field.transaction.before, revision: 1, promptVersion: "a") == nil)
        }
        // A bidi override or a right-to-left script outside the BMP (Adlam) reorders web text too.
        for text in ["\u{202E}Latin text.", "𞤀𞤢𞤤 world."] {
            field = try snapshot(text)
            #expect(CheckedDraft(field, captured: text, text: text, revision: 1, promptVersion: "a") == nil)
        }
    }
}
