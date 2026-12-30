import Foundation

/// The one clock of a walkthrough: whole milliseconds since it started, for speech, marks, pointer and frames alike.
/// Everything is timed in host uptime first (`CaptureInstant`), so nothing here depends on the wall clock moving.
public struct ShowClock: Equatable, Sendable {
    /// When the walkthrough started: its millisecond zero.
    public let origin: CaptureInstant

    public init(origin: CaptureInstant) { self.origin = origin }

    /// Milliseconds since the start, rounded down so that order is kept; nil before the start, which is not part of
    /// the walkthrough.
    public func milliseconds(at instant: CaptureInstant) -> Int? {
        instant.checkedDuration(since: origin).map { Int($0.nanoseconds / 1_000_000) }
    }

    public func instant(atMs milliseconds: Int) -> CaptureInstant { origin + .milliseconds(milliseconds) }
}
