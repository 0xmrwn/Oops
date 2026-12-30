import CoreGraphics

/// Where the pointer went, in as few samples as tell it: one that rests adds none, and a long walkthrough keeps every
/// other one rather than growing without end.
public struct ShowPointerTrack: Equatable, Sendable {
    /// Between samples: enough to follow a hand.
    public static let intervalMs = 50

    private let clock: ShowClock
    private let display: ShowDisplay
    private let limit: Int
    private var spacing = ShowPointerTrack.intervalMs
    public private(set) var samples: [ShowPointerSample] = []

    /// `limit` samples are half an hour of a pointer that never stops.
    public init(clock: ShowClock, display: ShowDisplay, limit: Int = 36_000) {
        self.clock = clock; self.display = display; self.limit = max(limit, 2)
    }

    /// Adds the pointer at `location`, a global point as `CGEvent` gives it.
    public mutating func add(_ location: CGPoint, at instant: CaptureInstant) {
        guard let atMs = clock.milliseconds(at: instant) else { return }
        let position = display.point(atGlobal: location)
        if let last = samples.last {
            // Going to another display or coming back is always told; a timer may come a little early.
            let crossed = (last.position == nil) != (position == nil)
            guard atMs >= last.atMs, position != last.position, crossed || atMs - last.atMs >= spacing - 10 else { return }
        }
        if samples.count >= limit {
            samples = samples.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
            spacing *= 2
        }
        samples.append(ShowPointerSample(atMs: atMs, position: position))
    }
}
