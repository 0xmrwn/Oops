@testable import OopsCore
import XCTest

/// Hex's tests of its word-time correction (`src/capture_host.rs` at c9dc162), then what Oops adds around it.
final class SpeechWordLagTests: XCTestCase {
    private let unified = SpeechModelCatalog.model(id: "parakeet_unified_en")

    func testWordTimesMoveEarlierByTheMeasuredLag() throws {
        let lag = try XCTUnwrap(SpeechWordLag.of(unified))
        // The first word counts as after a pause; "three" follows one of 400 ms, "four" only 200 ms.
        let corrected = lag.correcting(spans([("one", 600, 900), ("two", 900, 1_200), ("three", 1_600, 1_900), ("four", 2_100, 2_150)]))
        XCTAssertEqual(corrected, spans([("one", 80, 705), ("two", 620, 1_005), ("three", 1_080, 1_705), ("four", 1_820, 1_955)]))
        // Times stay at 0 or later and never go backwards.
        let clamped = lag.correcting(spans([("a", 100, 150), ("b", 1_000, 1_300), ("c", 900, 950)]))
        XCTAssertEqual(clamped, spans([("a", 0, 0), ("b", 480, 1_105), ("c", 620, 1_105)]))
    }

    func testOnlyAMeasuredModelAndFileIsCorrected() throws {
        for (id, _, lag) in SpeechWordLag.measured {
            XCTAssertEqual(SpeechWordLag.of(SpeechModelCatalog.model(id: id)), lag, "\(id) has a new pinned file: measure its lag again before keeping the correction")
        }
        XCTAssertNil(SpeechWordLag.of(try XCTUnwrap(SpeechModelCatalog.model(id: "parakeet_v3"))))
        XCTAssertNil(SpeechWordLag.of(nil))
        let raw = SpeechTranscription(text: "one two", words: spans([("one", 600, 900), ("two", 900, 1_200)]))
        XCTAssertEqual(raw.corrected(for: nil), raw)
    }

    func testTheTextAndTheSegmentsAreCorrectedAsOne() {
        let heard = SpeechTranscription(text: "One two.", words: spans([("One", 600, 900), ("two.", 900, 1_200)]), segments: spans([("One two.", 600, 1_200)]))
        let corrected = heard.corrected(for: SpeechWordLag.of(unified))
        XCTAssertEqual(corrected.text, heard.text)
        XCTAssertEqual(corrected.segments, spans([("One two.", 80, 1_005)]))
        XCTAssertEqual(corrected.segments.first?.startMs, corrected.words.first?.startMs)
        XCTAssertEqual(corrected.segments.last?.endMs, corrected.words.last?.endMs)
    }

    func testASpanIsTrimmedAndNeverRunsBackwards() {
        XCTAssertEqual(SpeechSpan(text: " hello ", startMs: -20, endMs: 480), SpeechSpan(text: "hello", startMs: 0, endMs: 480))
        XCTAssertEqual(SpeechSpan(text: "hello", startMs: 500, endMs: 480)?.endMs, 500)
        XCTAssertNil(SpeechSpan(text: "  ", startMs: 500, endMs: 600))
    }
}

/// Spans as a model would return them.
func spans(_ said: [(String, Int, Int)]) -> [SpeechSpan] {
    said.compactMap { SpeechSpan(text: $0.0, startMs: $0.1, endMs: $0.2) }
}
