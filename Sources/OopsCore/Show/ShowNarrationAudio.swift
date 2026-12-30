import Foundation

// Follows `Timeline` in Hex's `src/capture_host/timeline.rs` (github.com/anomalyco/hex at c9dc162; MIT, Copyright (c)
// 2026 Christopher Langton): lost audio becomes silence, so what comes after it stays in its place. It differs in
// keeping each block's own time, so a long recording doesn't drift, and in shortening a long loss.

/// The narration as the microphone gave it, and when each sample was captured. A speech engine is given `samples` and
/// counts from the first of them, knowing nothing of a microphone that started late or stopped for a while; only this
/// puts its times back on the walkthrough's clock. Whoever records appends to it and keeps no other copy.
public struct ShowNarrationAudio: Equatable, Sendable {
    /// How far a block may be from the samples before it and still follow them: more than block times jitter.
    static let jitter: Duration = .milliseconds(20)
    /// From here on, missing audio is a gap rather than a clock to catch up with.
    static let shortestGap: Duration = .milliseconds(100)
    /// How much can be missing at either end of a walkthrough without anything having gone wrong.
    static let longestLatency: Duration = .milliseconds(300)
    /// The most silence that stands for a gap: enough for the model to hear a pause, and for its times on either side
    /// to stay on their own side.
    static let longestSilence: Duration = .seconds(10)

    /// From `sample` on, samples follow each other from this instant.
    private struct Anchor: Equatable {
        let sample: Int
        let capturedAt: CaptureInstant
    }

    /// 16 kHz mono: what the engine is given.
    public private(set) var samples: [Float] = []
    private var anchors: [Anchor] = []
    private var lost: [(from: CaptureInstant, through: CaptureInstant)] = []

    public init() {}

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.samples == rhs.samples && lhs.anchors == rhs.anchors && lhs.lost.elementsEqual(rhs.lost, by: ==)
    }

    /// Adds a block of 16 kHz audio whose last sample was captured at `capturedThrough`.
    public mutating func append(_ block: [Float], capturedThrough: CaptureInstant) {
        guard !block.isEmpty else { return }
        let from = capturedThrough.subFrames(block.count, sampleRate: DictationCapture.sampleRate)
        if let expected = instant(ofSample: samples.count) {
            let missing = from.duration(since: expected)
            if missing >= Self.shortestGap {
                lost.append((expected, from))
                // Half the silence follows what came before it, half leads to what comes after.
                let half = samplesFor(min(missing, Self.longestSilence), sampleRate: DictationCapture.sampleRate) / 2
                samples.append(contentsOf: repeatElement(0, count: 2 * half))
                anchors.append(Anchor(sample: samples.count - half, capturedAt: from.subFrames(half, sampleRate: DictationCapture.sampleRate)))
            } else if max(missing, expected.duration(since: from)) > Self.jitter {
                anchors.append(Anchor(sample: samples.count, capturedAt: from))
            }
        } else {
            anchors.append(Anchor(sample: 0, capturedAt: from))
        }
        samples.append(contentsOf: block)
    }

    /// When the audio `milliseconds` after the first sample was captured, or the end of the audio when a model's time
    /// is past it; nil without any audio.
    func instant(atMs milliseconds: Int) -> CaptureInstant? {
        instant(ofSample: min(milliseconds * DictationCapture.sampleRate / 1_000, samples.count))
    }

    private func instant(ofSample sample: Int) -> CaptureInstant? {
        anchors.last { $0.sample <= sample }.map { $0.capturedAt + durationForFrames(sample - $0.sample, sampleRate: DictationCapture.sampleRate) }
    }

    /// The stretches of the walkthrough that were lost between two blocks. `isWhole` when the microphone was meant to be on
    /// from start to end, which only the recorder knows: then what is missing before the first block or after the last
    /// was lost too.
    public func gaps(clock: ShowClock, durationMs: Int, isWhole: Bool = false) -> [ShowGap] {
        var lost = lost
        if isWhole {
            let start = clock.origin, end = start + .milliseconds(durationMs)
            guard let first = instant(ofSample: 0), let last = instant(ofSample: samples.count) else {
                return durationMs > 0 ? [ShowGap(source: .microphone, startMs: 0, endMs: durationMs)] : []
            }
            // Devices take a moment to start and to hand over their last block.
            if first.duration(since: start) >= Self.longestLatency { lost.insert((start, first), at: 0) }
            if end.duration(since: last) >= Self.longestLatency { lost.append((last, end)) }
        }
        return lost.compactMap { from, through in
            guard let endMs = clock.milliseconds(at: through) else { return nil }
            let startMs = clock.milliseconds(at: from) ?? 0
            return startMs < min(endMs, durationMs) ? ShowGap(source: .microphone, startMs: startMs, endMs: min(endMs, durationMs)) : nil
        }
    }
}
