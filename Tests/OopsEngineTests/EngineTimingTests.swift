import CTranscribe
@testable import OopsCore
@testable import OopsEngine
import Synchronization
import XCTest

/// Word and segment times through the engine. With OOPS_TEST_MODEL set to a model that times words, the fixture sentence
/// runs for real; the rest runs on a stand-in.
final class EngineTimingTests: XCTestCase {
    private let unified = URL(fileURLWithPath: "/models/parakeet-unified-en-0.6b-Q8_0.gguf")

    func testARealModelTimesTheTextItWrites() async throws {
        let path = try EngineStreamingTests.testModel()
        let engine = TranscribeEngine()
        try await engine.load(model: URL(fileURLWithPath: path))
        let samples = try EngineStreamingTests.samples(EngineStreamingTests.fixtures.appendingPathComponent("sentence.wav"))
        let plain = try await engine.transcribe(samples)
        let heard = try await engine.transcribeTimed(samples)
        XCTAssertEqual(heard.text, plain)
        if SpeechWordLag.of(SpeechModelCatalog.model(atPath: path)) == nil, heard.words.isEmpty { throw XCTSkip("\(path) doesn't time words") }
        XCTAssertFalse(heard.words.isEmpty, "a model measured for its word times returned none")
        XCTAssertEqual(heard.words.map(\.text).joined(separator: " "), plain)
        XCTAssertEqual(heard.words.map(\.startMs), heard.words.map(\.startMs).sorted())
        XCTAssertLessThanOrEqual(try XCTUnwrap(heard.words.last).endMs, samples.count / 16 + 100)

        // Nothing of one run is left in the next, whatever came between them.
        let half = try await engine.transcribeTimed(Array(samples.prefix(samples.count / 2)))
        XCTAssertLessThan(half.words.count, heard.words.count)
        XCTAssertEqual(half.words.map(\.text).joined(separator: " "), half.text)
        let empty = try await engine.transcribeTimed([])
        XCTAssertEqual(empty, SpeechTranscription(text: ""))
        let silence = try await engine.transcribeTimed([Float](repeating: 0, count: 16_000))
        XCTAssertEqual(silence.words.map(\.text).joined(separator: " "), silence.text)
        if SpeechModelCatalog.model(atPath: path)?.streams == true {
            let cancelled = try await engine.startStream(language: nil, vocabulary: nil)
            await cancelled.append(samples)
            await cancelled.cancel()
            let stream = try await engine.startStream(language: nil, vocabulary: nil)
            await stream.append(samples)
            let written = try await stream.finishTimed()
            XCTAssertEqual(written, heard)
        }
        let again = try await engine.transcribeTimed(samples)
        XCTAssertEqual(again, heard)
        await engine.unload()
    }

    func testOnlyAMeasuredModelsTimesAreCorrected() async throws {
        let (engine, log) = make()
        // Through the protocol, so the engine's own answers, not the default without times.
        let speech: any SpeechEngine = engine
        try await engine.load(model: unified)
        let measured = try await speech.transcribeTimed([0.1, 0.2], language: "en", vocabulary: nil)
        XCTAssertEqual(measured, SpeechTranscription(text: "2 samples", words: [span("2", 480, 805), span("samples", 720, 1_105)].compactMap(\.self)))
        try await engine.load(model: URL(fileURLWithPath: "/models/parakeet-tdt-0.6b-v3-Q8_0.gguf"))
        let other = try await speech.transcribeTimed([0.1, 0.2], language: "en", vocabulary: nil)
        XCTAssertEqual(other.words, [span("2", 1_000, 1_000), span("samples", 1_000, 1_300)].compactMap(\.self))
        // One run each.
        XCTAssertEqual(log.runs, [2, 2])
    }

    func testAStreamsTimesAreThoseOfItsFinalRun() async throws {
        let (engine, log) = make()
        try await engine.load(model: unified)
        let first: any SpeechStream = try await engine.startStream(language: nil, vocabulary: nil)
        await first.append([0.1, 0.2, 0.3])
        let heard = try await first.finishTimed()
        XCTAssertEqual(heard.text, "3 samples")
        XCTAssertEqual(heard.words.map(\.text), ["3", "samples"])
        XCTAssertEqual(log.runs, [3])
        let again = try await first.finishTimed()
        XCTAssertEqual(again, SpeechTranscription(text: ""))

        let cancelled = try await engine.startStream(language: nil, vocabulary: nil)
        await cancelled.append([0.1])
        await cancelled.cancel()
        let afterCancel = try await cancelled.finishTimed()
        XCTAssertEqual(afterCancel, SpeechTranscription(text: ""))
        let silent = try await engine.startStream(language: nil, vocabulary: nil)
        let nothing = try await silent.finishTimed()
        XCTAssertEqual(nothing, SpeechTranscription(text: ""))
        XCTAssertEqual(log.runs, [3])
    }

    func testAnEngineThatOnlyWritesTextIsAskedOnceAndStaysUntimed() async throws {
        let hosted = TextOnly()
        let heard = try await hosted.transcribeTimed([0.1], language: "fr", vocabulary: nil)
        XCTAssertEqual(heard, SpeechTranscription(text: "Déplace ça."))
        XCTAssertEqual(hosted.asked, 1)
        let streamed = try await hosted.startStream(language: nil, vocabulary: nil).finishTimed()
        XCTAssertEqual(streamed, SpeechTranscription(text: "Déplace ça."))
        XCTAssertEqual(hosted.asked, 2)
    }

    func testTheKindOfTimesARunReturnsDecidesWhatIsRead() {
        XCTAssertEqual(TimingLevel(TRANSCRIBE_TIMESTAMPS_TOKEN), .words)
        XCTAssertEqual(TimingLevel(TRANSCRIBE_TIMESTAMPS_WORD), .words)
        XCTAssertEqual(TimingLevel(TRANSCRIBE_TIMESTAMPS_SEGMENT), .segments)
        XCTAssertEqual(TimingLevel(TRANSCRIBE_TIMESTAMPS_NONE), .none)
        XCTAssertEqual(TimingLevel(TRANSCRIBE_TIMESTAMPS_AUTO), .none)
    }

    private func make() -> (TranscribeEngine, RunLog) {
        let log = RunLog()
        let release = TranscribeEngine.IdleRelease(after: .zero) { _ in }
        return (TranscribeEngine(idleRelease: release) { _ throws(SpeechEngineError) in Timed(log: log) }, log)
    }
}

private func span(_ text: String, _ start: Int, _ end: Int) -> SpeechSpan? { SpeechSpan(text: text, startMs: start, endMs: end) }

private final class RunLog: Sendable {
    private let state = Mutex([Int]())
    var runs: [Int] { state.withLock { $0 } }
    func run(_ count: Int) { state.withLock { $0.append(count) } }
}

/// A model that times each word it writes, the first at one second.
private final class Timed: LoadedModel {
    private let log: RunLog

    init(log: RunLog) { self.log = log }

    func run(_ samples: [Float], language: String?, vocabulary: VocabularyDelivery?) throws(SpeechEngineError) -> String {
        log.run(samples.count)
        return "\(samples.count) samples"
    }

    func runTimed(_ samples: [Float], language: String?, vocabulary: VocabularyDelivery?) throws(SpeechEngineError) -> SpeechTranscription {
        let text = try run(samples, language: language, vocabulary: vocabulary)
        return SpeechTranscription(text: text, words: [span("\(samples.count)", 1_000, 1_000), span("samples", 1_000, 1_300)].compactMap(\.self))
    }

    func beginStream(_ context: SpeechModelLiveContext, language: String?) throws(SpeechEngineError) {}
    /// The live words, which no time is ever read for.
    func feedStream(_ samples: [Float]) throws(SpeechEngineError) -> LiveWords? { LiveWords(stable: "tentative") }
}

/// An engine that returns text and nothing else, as a hosted one does.
private final class TextOnly: SpeechEngine, SpeechStream {
    private let calls = Mutex(0)
    var asked: Int { calls.withLock { $0 } }
    let words = AsyncStream<LiveWords> { $0.finish() }

    func load(model url: URL) async throws {}
    func warmUp(model url: URL) async throws {}
    func unload() async {}
    func transcribe(_ samples: [Float], language: String?, vocabulary: VocabularyDelivery?) async throws -> String { try await finish() }
    func startStream(language: String?, vocabulary: VocabularyDelivery?) async throws -> any SpeechStream { self }
    func append(_ samples: [Float]) async {}
    func cancel() async {}
    func finish() async throws -> String {
        calls.withLock { $0 += 1 }
        return "Déplace ça."
    }
}
