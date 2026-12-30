import Foundation

/// Something at a moment of a walkthrough.
public enum ShowEvent: Equatable, Sendable {
    case gap(ShowGap)
    /// A timed word or segment.
    case speech(ShowTextRange)
    case mark(ShowMark)
    /// A frame Oops picked itself. A mark's frame belongs to the mark.
    case frame(ShowFrame)

    public var atMs: Int {
        switch self {
        case .gap(let gap): gap.startMs
        case .speech(let range): range.startMs
        case .mark(let mark): mark.atMs
        case .frame(let frame): frame.requestedMs
        }
    }
}

public extension ShowSession {
    /// The walkthrough in one order, the same every time. Within a millisecond: a gap, then what was said, then marks,
    /// then frames, so a mark follows the word it was made on, as `ShowTranscript.place` has it; within a kind, the order
    /// of the file. Untimed narration isn't in it.
    var events: [ShowEvent] {
        let kinds: [[ShowEvent]] = [
            gaps.map(ShowEvent.gap),
            (transcript?.ranges ?? []).map(ShowEvent.speech),
            marks.map(ShowEvent.mark),
            frames.filter { $0.mark == nil }.map(ShowEvent.frame)
        ]
        // Swift's sort is stable in practice but not by contract, so the place in the list breaks ties.
        return kinds.joined().enumerated().sorted { ($0.element.atMs, $0.offset) < ($1.element.atMs, $1.offset) }.map(\.element)
    }
}
