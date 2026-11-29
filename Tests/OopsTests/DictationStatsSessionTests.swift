@testable import Oops
import OopsCore
import XCTest

/// The stats row each dictation ending hands over, over the session fakes: numbers and names, never text.
@MainActor final class DictationStatsSessionTests: XCTestCase {
    private var rows: [Stats.Dictation] = []

    private var history: DictationSession.History {
        DictationSession.History(model: { "Parakeet v3" }, stats: { [weak self] in self?.rows.append($0) })
    }

    private func dictate(_ run: DictationSessionRun) async throws {
        run.press(0)
        try await run.until { run.drop.states.last == .recording }
        run.release(1_200)
        try await run.until { [.left, .kept, .written].contains(run.drop.states.last) }
        try await run.settle()
    }

    func testAWrittenDictationCountsItsWordsTimeModelAndCleanup() async throws {
        let cleanup = DictationSession.Cleanup(vocabulary: { .fuzzyReplacement(["Tailscale"]) }, small: { SmallCleanups(fillers: true) },
                                               language: { "en-GB" }, mode: { .basic })
        let run = try DictationSessionRun(self, mode: .holdOnly, engine: FakeSpeechEngine(text: "um open tail scale now"), cleanup: cleanup,
                                          history: history)
        try await dictate(run)
        XCTAssertEqual(run.inserts.texts, ["open Tailscale now"])
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(row.outcome, .written)
        XCTAssertEqual(row.words, 3)
        XCTAssertGreaterThan(row.durationMs, 0)
        XCTAssertNotNil(row.seconds)
        XCTAssertEqual(row.model, "Parakeet v3")
        XCTAssertEqual(row.language, "en")
        XCTAssertEqual(row.cleanup, "basic")
        XCTAssertEqual(row.fillersRemoved, 1)
        XCTAssertEqual(row.vocabularyReplacements, 1)
        XCTAssertNil(row.app, "the app fills in the app's name")
    }

    func testEachInsertEndingMapsToAnOutcome() async throws {
        let cases: [(InsertOutcome, Stats.Dictation.Outcome?)] = [
            (.unconfirmed, .written), (.refused(.noEditor), nil), (.refused(.cancelled), .cancelled),
            (.refused(.secureField), nil), (.refused(.appDenied), nil),
        ]
        for (insert, expected) in cases {
            rows = []
            let run = try DictationSessionRun(self, mode: .holdOnly, history: history)
            run.inserts.outcome = insert
            run.press(0)
            try await run.until { run.drop.states.last == .recording }
            run.release(1_200)
            try await run.until { run.drop.states.count >= 3 }
            try await run.settle()
            XCTAssertEqual(rows.map(\.outcome), expected.map { [$0] } ?? [], "\(insert)")
        }
    }

    func testWordsNoFieldTookCountOnceTheirCopyIsPressed() async throws {
        let run = try DictationSessionRun(self, mode: .holdOnly, history: history)
        run.inserts.outcome = .refused(.noEditor)
        try await dictate(run)
        XCTAssertEqual(run.drop.states.last, .kept)
        XCTAssertEqual(rows.count, 0, "an offer alone delivers nothing")
        let copy = try XCTUnwrap(run.drop.action)
        copy.perform()
        copy.perform()
        XCTAssertEqual(rows.map(\.outcome), [.copied], "once per recording")
        XCTAssertEqual(rows.first?.words, 1)

        rows = []
        let ignored = try DictationSessionRun(self, mode: .holdOnly, history: history)
        ignored.inserts.outcome = .refused(.noEditor)
        try await dictate(ignored)
        XCTAssertEqual(ignored.drop.states.last, .kept)
        ignored.session.paste("An entry")
        try await ignored.until { ignored.inserts.texts.count == 2 }
        try await ignored.until { ignored.drop.states.filter { $0 == .kept }.count == 2 }
        try XCTUnwrap(ignored.drop.action).perform()
        XCTAssertEqual(rows.count, 0, "an ignored offer counts nothing, and an entry's Copy is no dictation")
    }

    func testNothingHeardCountsAsEmpty() async throws {
        let run = try DictationSessionRun(self, mode: .holdOnly, engine: FakeSpeechEngine(text: "  "), history: history)
        try await dictate(run)
        XCTAssertEqual(rows.map(\.outcome), [.empty])
        XCTAssertEqual(rows.first?.words, 0)
    }

    func testEscapeCountsACancelledDictation() async throws {
        let run = try DictationSessionRun(self, mode: .holdOnly, history: history)
        run.press(0)
        try await run.until { run.drop.states.last == .recording }
        run.session.cancel()
        try await run.until { run.drop.states.last == .left }
        XCTAssertEqual(rows.map(\.outcome), [.cancelled])
    }

    func testCleanUpWithAIAndPastesAddNoRow() async throws {
        let cleanup = DictationSession.Cleanup(mode: { .basic }, available: { true }, backend: { HelloBackend() }, timeout: .milliseconds(200),
                                               replace: { _, _ in .replaced })
        let run = try DictationSessionRun(self, mode: .holdOnly, cleanup: cleanup, history: history)
        try await dictate(run)
        XCTAssertEqual(run.drop.states.last, .written)
        try XCTUnwrap(run.drop.action).perform()
        try await run.until { run.drop.states.last == .left }
        run.session.paste("An entry")
        run.session.pasteLast()
        try await run.until { run.inserts.texts.count == 3 }
        try await run.settle()
        XCTAssertEqual(rows.map(\.outcome), [.written])
    }
}

/// A cleanup model that always answers "Hello.".
private struct HelloBackend: CorrectionBackend {
    func complete(_ text: String, instructions: String, deadline: Duration) async throws -> String { #"{"text":"Hello."}"# }
    func prepare(instructions: String) async {}
}
