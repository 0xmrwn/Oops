import Foundation

// A port of Hex's word-time correction (github.com/anomalyco/hex, `WordLag`, `WORD_LAGS` and `corrected_words` in
// `src/capture_host.rs` at c9dc162; MIT, Copyright (c) 2026 Christopher Langton). See THIRD_PARTY_NOTICES.md.

/// How late a model's word times run, in milliseconds. A streaming-trained model writes a word once it has heard some
/// of what follows, so its times trail the voice, further after a pause.
public struct SpeechWordLag: Equatable, Sendable {
    let start: Int
    /// For the first word, and one at least `pause` after the end of the word before it.
    let startAfterPause: Int
    let pause: Int
    let end: Int

    /// Each measured model with the file it was measured on. A model or file without an entry keeps the times it
    /// returned: changing a pinned file drops its correction until it is measured again.
    static let measured: [(id: String, sha256: String, lag: SpeechWordLag)] = [
        // Hex's figures: the median against Apple's SpeechAnalyzer on 36 real captures, fitted on half of them and
        // checked on the other half.
        ("parakeet_unified_en", "4b50b6dd862bf6e346929aaf4f5eaacec003bfa3f56462d6c874b41ef2f38795",
         SpeechWordLag(start: 280, startAfterPause: 520, pause: 250, end: 195))
    ]

    /// A model's file was checked against its hash as it was downloaded; it isn't hashed again here.
    public static func of(_ model: SpeechModel?) -> SpeechWordLag? {
        measured.first { $0.id == model?.id && $0.sha256 == model?.artifact.sha256 }?.lag
    }

    /// `spans` moved earlier by the lag. Pauses are judged on the times as returned. Starts and ends stay at 0 or later
    /// and never go backwards; neighbours may overlap a little, since starts move further than ends.
    func correcting(_ spans: [SpeechSpan]) -> [SpeechSpan] {
        var previousEnd: Int?, earliestStart = 0, earliestEnd = 0
        return spans.compactMap { span in
            let paused = previousEnd.map { span.startMs - $0 >= pause } ?? true
            previousEnd = span.endMs
            earliestStart = max(span.startMs - (paused ? startAfterPause : start), earliestStart)
            earliestEnd = max(span.endMs - end, earliestStart, earliestEnd)
            return SpeechSpan(text: span.text, startMs: earliestStart, endMs: earliestEnd)
        }
    }
}

public extension SpeechTranscription {
    /// With its times corrected for the lag measured on the model that returned them; as it is without one. A segment
    /// starts and ends with its words, so it moves as they do.
    func corrected(for lag: SpeechWordLag?) -> SpeechTranscription {
        guard let lag else { return self }
        return SpeechTranscription(text: text, words: lag.correcting(words), segments: lag.correcting(segments))
    }
}
