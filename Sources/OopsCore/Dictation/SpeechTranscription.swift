import Foundation

/// What a speech engine heard, and when: the text `SpeechEngine.transcribe` gives, with the times the model itself
/// returned beside it. The text never depends on the times, and a model that has none leaves both lists empty.
public struct SpeechTranscription: Equatable, Sendable {
    public let text: String
    /// Empty when the model doesn't time words.
    public let words: [SpeechSpan]
    /// Empty when the model times nothing.
    public let segments: [SpeechSpan]

    public init(text: String, words: [SpeechSpan] = [], segments: [SpeechSpan] = []) {
        self.text = text; self.words = words; self.segments = segments
    }
}

/// A word or segment as the model wrote it, in milliseconds from the first sample the engine was given: where that
/// falls on any other clock is for whoever recorded the samples to say.
public struct SpeechSpan: Equatable, Sendable {
    public let text: String
    public let startMs: Int
    public let endMs: Int

    /// Trimmed, from 0, and ending no earlier than it starts; nil when it says nothing.
    public init?(text: String, startMs: Int, endMs: Int) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        self.text = text; self.startMs = max(startMs, 0); self.endMs = max(endMs, self.startMs)
    }
}
