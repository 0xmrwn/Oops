@testable import Oops
import OopsCore
import XCTest

/// What the dictation debug log gets from a dictation heard from a fixture audio file: a complete record with the
/// samples the model received, and nothing for words a password field kept from the disk.
@MainActor final class DictationDebugSessionTests: XCTestCase {
    private var records: [(record: DictationDebugRecord, audio: [Float])] = []
    private var history: DictationSession.History {
        var history = DictationSession.History(model: { "Parakeet" })
        history.debug = { [weak self] in self?.records.append(($0, $1)) }
        return history
    }

    private func dictate(_ run: DictationSessionRun) async throws {
        run.press(0)
        try await run.until { run.drop.states.last == .recording }
        run.release(1_200)
        try await run.until { run.drop.states.count >= 3 }
        try await run.settle()
    }

    func testAFinishedDictationIsRecordedWithItsAudioAndEachStep() async throws {
        let run = try DictationSessionRun(self, mode: .holdOnly, engine: FakeSpeechEngine(text: " um hello"), language: "en",
                                          cleanup: .init(small: { SmallCleanups(fillers: true) }, language: { "en" }, mode: { .basic }), history: history)
        try await dictate(run)
        let (record, audio) = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(record.outcome, .written)
        XCTAssertEqual(record.raw, " um hello", "the model's transcript, untouched")
        XCTAssertEqual(record.written, run.inserts.texts.first)
        XCTAssertEqual(record.prepared, record.written, "no cleanup model ran")
        XCTAssertNotEqual(record.prepared, record.raw, "the small cleanups ran")
        XCTAssertEqual(record.model, "Parakeet"); XCTAssertEqual(record.language, "en"); XCTAssertEqual(record.engine, "local")
        XCTAssertEqual(record.cleanup, "basic")
        XCTAssertGreaterThan(audio.count, 0)
        XCTAssertEqual(Double(record.durationMs), Double(audio.count * 1_000) / Double(DictationCapture.sampleRate), accuracy: 1, "history's measurement")
        XCTAssertNotNil(record.timings.transcription); XCTAssertNotNil(record.timings.cleanup); XCTAssertNotNil(record.timings.insert)
        XCTAssertNotNil(record.timings.total)
    }

    func testAFailedTranscriptionKeepsItsAudioAndError() async throws {
        let engine = FakeSpeechEngine(text: "Hello")
        await engine.fail(with: .transcriptionFailed("broken"))
        let run = try DictationSessionRun(self, mode: .holdOnly, engine: engine, history: history)
        try await dictate(run)
        let (record, audio) = try XCTUnwrap(records.first)
        XCTAssertEqual(record.outcome, .failed)
        XCTAssertNil(record.raw)
        XCTAssertEqual(record.error.map { $0.contains("broken") }, true)
        XCTAssertGreaterThan(audio.count, 0)
    }

    func testWordsKeptFromTheDiskAreNotRecorded() async throws {
        for refusal in [InsertRefusal.secureField, .appDenied, .appTurnedOff] {
            let run = try DictationSessionRun(self, mode: .holdOnly, history: history)
            run.inserts.outcome = .refused(refusal)
            try await dictate(run)
        }
        XCTAssertTrue(records.isEmpty)
    }

    func testTheStoreWritesTheSamplesTheModelHeard() async throws {
        let run = try DictationSessionRun(self, mode: .holdOnly, history: history)
        try await dictate(run)
        let (record, audio) = try XCTUnwrap(records.first)
        let directory = FileManager.default.temporaryDirectory.appending(path: "dictation-debug-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = DictationDebugStore(directory: directory)
        store.append(record, audio: audio, sampleRate: DictationCapture.sampleRate)
        guard case .dictation(let kept)? = store.entries().first else { return XCTFail("expected a dictation") }
        let file = try XCTUnwrap(kept.audio)
        XCTAssertEqual(file.frames, audio.count); XCTAssertEqual(file.sampleRate, 16_000); XCTAssertEqual(file.format, "pcm_f32le")
        let read = try DictationAudioFile.read(directory.appending(path: file.file))
        XCTAssertEqual(read.rate, 16_000)
        XCTAssertEqual(read.samples, audio, "lossless")
    }
}
