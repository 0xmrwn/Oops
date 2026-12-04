import Foundation
import OopsCore

/// Paste last dictation and history entries, written again at the caret. History is the one place dictated words
/// outlive the run: the session hands it each finished dictation and reads Paste last's text from it.
extension DictationSession {
    /// The history the session records into (`DictationHistoryModel` in the app); `.none` keeps nothing past the run.
    struct History {
        /// The speech model's name, read when a recording starts, as the language is.
        var model: @MainActor () -> String? = { nil }
        /// A finished dictation's text, the language hint (nil: automatic) and model it ran with, and how long the
        /// microphone listened, in milliseconds.
        var record: @MainActor (_ text: String, _ language: String?, _ model: String?, _ durationMs: Int) -> Void = { _, _, _, _ in }
        /// "Clean up with AI" replaced the text the last recorded dictation wrote.
        var replaceLast: @MainActor (String) -> Void = { _ in }
        /// What Paste last dictation writes, given the transcript held in memory.
        var last: @MainActor (_ inMemory: String?) -> String? = { $0 }
        /// Each dictation's ending, in numbers only, for the stats; told whether or not History keeps anything.
        var stats: @MainActor (Stats.Dictation) -> Void = { _ in }
        /// Each dictation's debug record and the samples the model heard; the app keeps them only while the dictation
        /// debug log is on. Never called for words a password field or a turned-off app kept from the disk.
        var debug: @MainActor (_ record: DictationDebugRecord, _ audio: [Float]) -> Void = { _, _ in }

        static let none = History()
    }

    /// Writes the last dictation again at the caret, once no dictation is under way.
    func pasteLast() { events.yield(.pasteLast) }

    /// Writes a history entry's `text` at the caret, as Paste last does. It records nothing.
    func paste(_ text: String) { events.yield(.paste(text)) }

    /// Whether Paste last dictation has anything to write.
    var canPasteLast: Bool { history.last(lastTranscript) != nil }

    /// Paste last dictation or a history entry, as Hex's recovery: never past a dictation under way, and with nothing
    /// to write, nothing. Where no field has focus, the drop offers to copy `text`. `what` names it in the log.
    func writeAgain(_ text: String?, what: String) async {
        guard !holdsDrop, !activation.isRecording, let text else {
            return Self.log.notice("paste \(what, privacy: .public) refused busy=\(self.holdsDrop, privacy: .public) kept=\(text != nil, privacy: .public)")
        }
        // Held as a dictation holds it, so Fix can't start on the draft this is about to change, nor this
        // write into one Fix is working on.
        guard drop.claim(busy: { [weak self] in self?.holdsDrop == true }) else {
            status(CorrectionSession.dropTaken)
            return Self.log.notice("paste \(what, privacy: .public) refused=dropHeld")
        }
        holdsDrop = true
        // The drop's Copy now copies this entry, which counts as no dictation.
        copyRow = nil
        let ending = Self.ending(await insert(text))
        // Written: nothing to show. Otherwise the drop says why, as after a dictation.
        if ending == .done { holdsDrop = false } else { conclude(ending, copying: text) }
    }

    /// Counts how a recording ended. A paste from history or Paste last never comes here, nor does a later cleanup of
    /// the same words: one recording, one row.
    func count(_ outcome: Stats.Dictation.Outcome, durationMs: Int = 0) {
        history.stats(row(outcome, durationMs: durationMs))
    }

    /// The row for the recording now ending.
    func row(_ outcome: Stats.Dictation.Outcome, text: String = "", durationMs: Int = 0, seconds: Double? = nil,
             counts: DictationText.Counts = .init()) -> Stats.Dictation {
        // The language the cleanup settled on (Automatic resolved where the model knows it), without its region.
        let code = (plan.language ?? language).map { String($0.prefix { $0 != "-" && $0 != "_" }).lowercased() }
        return Stats.Dictation(date: .now, outcome: outcome, words: Words.count(in: text), durationMs: durationMs, seconds: seconds,
                               model: historyModel, language: code == "auto" ? nil : code, cleanup: plan.mode.rawValue,
                               fillersRemoved: counts.fillersRemoved, vocabularyReplacements: counts.vocabularyReplacements)
    }

    /// How an insert's outcome counts; nil for words a field or app refused, which no one received.
    static func counted(_ outcome: InsertOutcome) -> Stats.Dictation.Outcome? {
        switch outcome {
        case .inserted, .unconfirmed: .written
        case .refused(.noEditor): .copied
        case .refused(.cancelled): .cancelled
        case .refused(.empty): .empty
        default: nil
        }
    }
}
