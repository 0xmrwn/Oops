import Foundation

/// What was said, exactly as the speech model wrote it, and when as far as the model can tell. The text is the record:
/// the ranges only point into it, so bad or missing timing never costs a word.
public struct ShowTranscript: Codable, Equatable, Sendable {
    /// How finely the model timed the text. Never finer than what it returned.
    public enum Timing: String, Codable, Sendable { case words, segments, untimed }

    public let text: String
    public let timing: Timing
    /// The timed words or segments, in the order of the text; empty when untimed. Text between two ranges is still
    /// part of the narration, only untimed.
    public let ranges: [ShowTextRange]

    /// A narration without timing.
    public init(untimed text: String) { self.text = text; timing = .untimed; ranges = [] }

    /// A narration timed by the model. Ranges that don't fit the text or the walkthrough are not repaired: the whole
    /// narration is kept, untimed.
    public init(text: String, timing: Timing, ranges: [ShowTextRange], durationMs: Int) {
        let timed = ShowTranscript(text: text, timing: timing, uncheckedRanges: ranges)
        self = timed.isConsistent(durationMs: durationMs) ? timed : ShowTranscript(untimed: text)
    }

    private init(text: String, timing: Timing, uncheckedRanges ranges: [ShowTextRange]) {
        self.text = text; self.timing = timing; self.ranges = ranges
    }

    /// Whether the ranges say what the text says, in its order and without overlap, within the walkthrough.
    func isConsistent(durationMs: Int) -> Bool {
        guard ranges.isEmpty == (timing == .untimed) else { return false }
        let scalars = Array(text.unicodeScalars)
        var textEnd = 0, startMs = 0
        for range in ranges {
            let said = Array(range.text.unicodeScalars)
            guard !said.isEmpty, range.offset >= textEnd, range.offset <= scalars.count - said.count,
                  scalars[range.offset ..< range.offset + said.count].elementsEqual(said),
                  range.startMs >= startMs, range.endMs >= range.startMs, range.endMs <= durationMs else { return false }
            textEnd = range.offset + said.count
            startMs = range.startMs
        }
        return true
    }

    /// Where a moment falls in the narration. With words, that is after the word being said; with segments only, the
    /// segment being said, and nothing about where in it.
    public func place(atMs milliseconds: Int) -> ShowSpeechPlace {
        guard timing != .untimed else { return .unknown }
        return ranges.last { $0.startMs <= milliseconds }.map(ShowSpeechPlace.during) ?? .beforeSpeech
    }
}

/// One timed word or segment of a narration.
public struct ShowTextRange: Codable, Equatable, Sendable {
    /// Where it starts in the narration, in Unicode code points: what Python and jq count.
    public let offset: Int
    /// The same characters as in the narration, with their accents and punctuation.
    public let text: String
    public let startMs: Int
    public let endMs: Int

    public init(offset: Int, text: String, startMs: Int, endMs: Int) {
        self.offset = offset; self.text = text; self.startMs = startMs; self.endMs = endMs
    }
}

public enum ShowSpeechPlace: Equatable, Sendable {
    /// The narration has no timing: the moment stands beside the text, not in it.
    case unknown
    case beforeSpeech
    /// The last word or segment that had started by then, whether or not it had ended.
    case during(ShowTextRange)
}
