/// One walkthrough at a time, from the press that asks for it to its end. Each has a number, which everything that
/// answers late (a permission, a capture starting, a file being written) hands back: an answer for a walkthrough that
/// was discarded or replaced meanwhile changes nothing.
public struct ShowRun: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        /// Waiting for the person to allow something. Nothing is recording.
        case permission(ShowNeed)
        case starting
        case recording
        /// Stopped, and being written.
        case finalizing
        case ready
        case cancelled
        case failed(ShowFailure)
    }

    public private(set) var phase = Phase.idle
    public private(set) var number = 0
    /// The marks made so far, numbered from 1.
    public private(set) var marks = 0

    public init() {}

    /// At work: Show alone holds the microphone and the capsule.
    public var isBusy: Bool { [.starting, .recording, .finalizing].contains(phase) }

    /// A new walkthrough's number; nil while one is at work.
    public mutating func begin() -> Int? {
        guard !isBusy else { return nil }
        number += 1; marks = 0; phase = .starting
        return number
    }

    /// Something has to be allowed first, or something else once the last was.
    public mutating func needs(_ need: ShowNeed, take: Int) -> Bool {
        guard isAsking(take) || take == number && phase == .starting else { return false }
        phase = .permission(need)
        return true
    }

    /// What was missing is allowed. The person presses again: a recording never starts out of a system prompt.
    public mutating func allowed(_ take: Int) -> Bool {
        guard isAsking(take) else { return false }
        phase = .idle
        return true
    }

    /// Drops the question: an answer to it that is still on its way changes nothing. False when none was asked.
    public mutating func withdraw() -> Bool {
        guard isAsking(number) else { return false }
        phase = .idle
        return true
    }

    /// Whether `take` still waits for the person to allow something.
    public func isAsking(_ take: Int) -> Bool {
        if case .permission = phase { take == number } else { false }
    }

    public mutating func started(_ take: Int) -> Bool { move(take, from: [.starting], to: .recording) }

    /// The new mark's number; nil unless recording.
    public mutating func mark() -> Int? {
        guard phase == .recording else { return nil }
        marks += 1
        return marks
    }

    /// Stops the recording; false when there is none to stop.
    public mutating func finish() -> Bool { move(number, from: [.recording], to: .finalizing) }

    public mutating func finished(_ take: Int) -> Bool { move(take, from: [.finalizing], to: .ready) }

    /// Throws away whatever is at work; false when nothing is.
    public mutating func discard() -> Bool { move(number, from: [.starting, .recording, .finalizing], to: .cancelled) }

    public mutating func fail(_ failure: ShowFailure, take: Int) -> Bool {
        move(take, from: [.starting, .recording, .finalizing], to: .failed(failure))
    }

    private mutating func move(_ take: Int, from: [Phase], to next: Phase) -> Bool {
        guard take == number, from.contains(phase) else { return false }
        phase = next
        return true
    }
}
