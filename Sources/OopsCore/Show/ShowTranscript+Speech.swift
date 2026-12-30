import Foundation

public extension ShowTranscript {
    /// The narration as a speech engine heard it, on the walkthrough's clock: its words when the model timed them, else
    /// its segments, else no timing. Times that can't be matched to the text are left out rather than guessed, and the
    /// text is kept whole whatever becomes of them.
    init(_ heard: SpeechTranscription, audio: ShowNarrationAudio, clock: ShowClock, durationMs: Int) {
        // A model writes every word it times, so a word out of place means the two don't match; the same short word a
        // little further on would be a wrong time. Segments are long enough to find past text the model left untimed.
        for (timing, spans, skipping) in [(Timing.words, heard.words, false), (.segments, heard.segments, true)] {
            guard let offsets = Self.offsets(of: spans, in: heard.text, skippingText: skipping) else { continue }
            let ranges = Self.ranges(spans, at: offsets, audio: audio, clock: clock, durationMs: durationMs)
            let timed = ShowTranscript(text: heard.text, timing: timing, ranges: ranges, durationMs: durationMs)
            if timed.timing != .untimed { self = timed; return }
        }
        self.init(untimed: heard.text)
    }

    /// Where each span is in the text, one after the other, in code points; nil when one isn't there. Text no span has
    /// may only be left out when `skippingText`, and then the span after it is a whole piece of text, never the end of
    /// another word.
    private static func offsets(of spans: [SpeechSpan], in text: String, skippingText: Bool) -> [Int]? {
        let scalars = Array(text.unicodeScalars)
        func isSpace(_ index: Int) -> Bool { !scalars.indices.contains(index) || scalars[index].properties.isWhitespace }
        var offsets: [Int] = [], next = 0
        for span in spans {
            let said = Array(span.text.unicodeScalars)
            var skipped = false
            while next + said.count <= scalars.count {
                if scalars[next ..< next + said.count].elementsEqual(said), !skipped || (isSpace(next - 1) && isSpace(next + said.count)) { break }
                if !isSpace(next) { skipped = true }
                guard skippingText || !skipped else { return nil }
                next += 1
            }
            guard next + said.count <= scalars.count else { return nil }
            offsets.append(next)
            next += said.count
        }
        return skippingText || (next ..< scalars.count).allSatisfy(isSpace) ? offsets : nil
    }

    /// The spans on the walkthrough's clock. What was said before it started or after it ended stays in the text without
    /// a time; what runs over either end is cut there.
    private static func ranges(_ spans: [SpeechSpan], at offsets: [Int], audio: ShowNarrationAudio, clock: ShowClock,
                               durationMs: Int) -> [ShowTextRange] {
        var earliest = 0
        return zip(spans, offsets).compactMap { span, offset in
            guard let started = audio.instant(atMs: span.startMs), let ended = audio.instant(atMs: span.endMs),
                  let endMs = clock.milliseconds(at: ended) else { return nil }
            // Audio put back a little earlier (a microphone clock running fast) must not turn the order around.
            let startMs = max(clock.milliseconds(at: started) ?? 0, earliest)
            guard startMs <= durationMs else { return nil }
            earliest = startMs
            return ShowTextRange(offset: offset, text: span.text, startMs: startMs, endMs: min(max(endMs, startMs), durationMs))
        }
    }
}
