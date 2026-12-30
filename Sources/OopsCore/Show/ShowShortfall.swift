import Foundation

/// The most a finished walkthrough lacks. It can still be handed over, and says so itself.
public enum ShowShortfall: Equatable, Sendable {
    /// There may have been speech, and none of it is written down.
    case transcript
    /// The microphone was lost for a while.
    case voice
    /// A mark without its picture, or no overview.
    case pictures
}

public extension ShowSession {
    var shortfall: ShowShortfall? {
        if speech == .unavailable { return .transcript }
        if gaps.contains(where: { $0.source == .microphone }) { return .voice }
        let pictured = Set(frames.compactMap(\.mark))
        return file(.overview) == nil || !marks.allSatisfy { pictured.contains($0.number) } ? .pictures : nil
    }

    /// When Oops takes a picture of a walkthrough without any of its own: the start, the end, and every few seconds between.
    static func moments(durationMs: Int) -> [Int] {
        // A hair before the end, where the movie still has a picture.
        let last = max(durationMs - 100, 0), count = min(max(last / 4_000 + 1, 2), 9)
        return last == 0 ? [0] : (0..<count).map { last * $0 / (count - 1) }
    }
}
