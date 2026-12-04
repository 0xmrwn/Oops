import XCTest
@testable import OopsCore

final class DictationDebugStoreTests: XCTestCase {
    private var directory: URL!
    override func setUp() { directory = FileManager.default.temporaryDirectory.appendingPathComponent("oops-dictations-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func record(_ date: String, text: String = "hello") -> DictationDebugRecord {
        var record = DictationDebugRecord(date: ISO8601DateFormatter().date(from: date)!, durationMs: 1_000, outcome: .written)
        record.raw = text; record.written = text
        return record
    }

    private func permissions(_ url: URL) throws -> Int? {
        (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
    }

    func testRecordsRoundTripWithTheirAudioAndLaterCleanups() throws {
        let store = DictationDebugStore(directory: directory)
        let dictation = record("2026-11-15T12:00:00Z")
        store.append(dictation, audio: [0, 0.5, -0.5, 1], sampleRate: 16_000)
        store.append(DictationDebugCleanup(dictation: dictation.id, date: ISO8601DateFormatter().date(from: "2026-11-15T12:01:00Z")!, text: "Hello."))
        let entries = store.entries()
        guard entries.count == 2, case .dictation(let kept) = entries[0] else { return XCTFail("expected a dictation then a cleanup") }
        XCTAssertEqual(entries[1], .cleanup(.init(dictation: dictation.id, date: ISO8601DateFormatter().date(from: "2026-11-15T12:01:00Z")!, text: "Hello.")))
        var expected = dictation
        expected.audio = .init(file: "audio/2026-11/\(dictation.id.uuidString).wav", sampleRate: 16_000, channels: 1, format: "pcm_f32le", frames: 4)
        XCTAssertEqual(kept, expected)
        let wav = try Data(contentsOf: directory.appendingPathComponent(try XCTUnwrap(kept.audio).file))
        XCTAssertEqual(wav.count, 58 + 16)
        XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(wav[20], 3, "IEEE float")
        XCTAssertEqual(try permissions(store.files()[0]), 0o600)
        XCTAssertEqual(try permissions(store.audioFiles()[0]), 0o600)
        XCTAssertEqual(try permissions(directory), 0o700)
        XCTAssertEqual(try permissions(store.audioDirectory), 0o700)
        let line = try String(contentsOf: store.files()[0], encoding: .utf8)
        XCTAssertTrue(line.hasPrefix(#"{"audio":"#) && line.contains(#""kind":"dictation""#) && line.contains(#""v":1"#))
    }

    func testFixsLogAndThisOneShareAFolderWithoutTouchingEachOther() throws {
        let fix = DebugLogStore(directory: directory), store = DictationDebugStore(directory: directory)
        fix.append(.attempt(DebugAttempt(outcome: .fixed)))
        store.append(record("2026-11-15T12:00:00Z"), audio: [0.1], sampleRate: 16_000)
        fix.flush(); store.flush()
        XCTAssertEqual(fix.files().count, 1); XCTAssertEqual(store.files().count, 1)
        try store.deleteAll()
        XCTAssertEqual(store.size, 0)
        XCTAssertEqual(fix.entries().count, 1)
    }

    func testPruningDropsOldMonthsWithTheirAudioThenTheCurrentMonthsOldestAudio() {
        let second = [Float](repeating: 0.25, count: 16_000)
        let store = DictationDebugStore(directory: directory, capacity: 200_000)
        store.append(record("2026-10-15T12:00:00Z"), audio: second, sampleRate: 16_000)
        store.append(record("2026-11-15T12:00:00Z"), audio: second, sampleRate: 16_000)
        store.flush()
        XCTAssertEqual(store.files().map(\.lastPathComponent), ["dictations-2026-10.jsonl", "dictations-2026-11.jsonl"])
        store.append(record("2026-11-16T12:00:00Z"), audio: second, sampleRate: 16_000)
        store.append(record("2026-11-17T12:00:00Z"), audio: second, sampleRate: 16_000)
        store.flush()
        XCTAssertEqual(store.files().map(\.lastPathComponent), ["dictations-2026-11.jsonl"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.audioDirectory.appendingPathComponent("2026-10").path))
        XCTAssertEqual(store.entries().count, 3, "the current month's records stay")
        XCTAssertEqual(store.audioFiles().count, 3)
        store.append(record("2026-11-18T12:00:00Z"), audio: second, sampleRate: 16_000)
        store.flush()
        XCTAssertEqual(store.entries().count, 4)
        XCTAssertEqual(store.audioFiles().count, 3, "the oldest audio went")
        XCTAssertLessThanOrEqual(store.size, 200_000)
    }

    /// The cost a dictation pays with the log on: handing over a minute of audio. Encoding and writing run on the store's
    /// queue, after the words have landed.
    func testHandingOverAMinuteOfAudioDoesNotHoldUpTheCaller() {
        let store = DictationDebugStore(directory: directory)
        let minute = (0 ..< 960_000).map { Float(sin(Double($0) / 20)) * 0.3 }
        var record = record("2026-11-15T12:00:00Z", text: String(repeating: "word ", count: 150))
        record.durationMs = 60_000
        let handed = ContinuousClock().measure { store.append(record, audio: minute, sampleRate: 16_000) }
        let written = ContinuousClock().measure { store.flush() }
        print("dictation debug log: hand-over \(handed), write \(written) for 60 s of audio")
        XCTAssertLessThan(handed, .milliseconds(20))
        XCTAssertEqual(store.audioFiles().count, 1)
    }
}
