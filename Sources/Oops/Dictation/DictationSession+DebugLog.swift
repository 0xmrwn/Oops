import Foundation
import OopsCore

/// What the dictation debug recorder (Settings → General → Debug tools) gets from a dictation: the audio the model
/// heard, its transcript at each step and how long each step took. History hands it on only while it's on.
extension DictationSession {
    /// The record for the recording that just ended, `seconds` long, before anything is transcribed.
    func debugRecord(seconds: Double, hosted: Bool) -> DictationDebugRecord {
        var record = DictationDebugRecord(engine: hosted ? "openai" : "local", durationMs: Int(seconds * 1_000))
        record.model = historyModel; record.language = language; record.cleanup = plan.mode.rawValue
        return record
    }

    /// Hands a finished record and the samples it was transcribed from to the recorder, timed from the release.
    func keep(_ record: DictationDebugRecord, audio samples: [Float], released: ContinuousClock.Instant) {
        var record = record
        record.timings.total = DebugLog.milliseconds(since: released)
        history.debug(record, samples)
    }

    /// How an insert's outcome is recorded; nil for words kept from a password field, an app Oops may not write in or
    /// one it is turned off in, which never reach the disk, and for words a field refused.
    static func debugOutcome(_ outcome: InsertOutcome) -> DictationDebugRecord.Outcome? {
        switch outcome {
        case .inserted: .written
        case .unconfirmed: .unconfirmed
        case .refused(.noEditor): .copied
        case .refused(.cancelled): .cancelled
        default: nil
        }
    }
}
