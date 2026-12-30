import AppKit
import OopsCore
import OSLog

/// Runs a walkthrough from its shortcut to its end. It works with whatever is in front, a text field or not, and
/// never takes focus. While it is at work it holds the capsule, so Fix, Dictate and Actions wait as they do for each
/// other and none of them can open the microphone under it.
@MainActor final class ShowController {
    static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")

    private(set) var take = ShowRun()
    private let access: any ShowAccessSource
    /// The display to record, read at the press.
    private let target: () -> ShowTarget?
    /// Why the app in front must not be recorded, read at the press.
    private let refusal: () -> ShowFailure?
    private let makeCapture: () -> any ShowCapture
    private let drop: any ShowDrop
    private let loudness: DictationLoudnessFeed
    /// Gives the keyboard exactly these commands.
    private let arm: ([ShowCommand]) -> Void
    private let status: (String) -> Void
    private let clipboard: NSPasteboard
    /// The handoff of a walkthrough as it is now, nil once it is gone. It throws when that can't be told for now.
    private let recall: (String) async throws -> String?
    /// The capture at work, nil once it has nothing left to stop.
    private var capture: any ShowCapture?
    private var recorded: ShowTarget?
    /// The screen refused a recording macOS had allowed: the next press asks again whether it still does.
    private var doubted = false
    private var ended = false
    /// The last one written, to copy again.
    private var last: ShowFinished?

    init(access: any ShowAccessSource, target: @escaping () -> ShowTarget?, refusal: @escaping () -> ShowFailure?,
         makeCapture: @escaping () -> any ShowCapture, drop: any ShowDrop, loudness: DictationLoudnessFeed,
         arm: @escaping ([ShowCommand]) -> Void, status: @escaping (String) -> Void,
         clipboard: NSPasteboard, recall: @escaping (String) async throws -> String?) {
        self.access = access; self.target = target; self.refusal = refusal; self.makeCapture = makeCapture
        self.drop = drop; self.loudness = loudness; self.arm = arm; self.status = status
        self.clipboard = clipboard; self.recall = recall
    }

    /// The shortcut: starts a walkthrough, or stops the one recording. Pressed again before anything has been
    /// recorded it takes the press back, and while the last one is being written it does nothing.
    func toggle() {
        switch take.phase {
        case .recording: stop()
        case .starting: discard()
        case .finalizing: break
        case .idle, .permission, .ready, .cancelled, .failed: begin()
        }
    }

    /// What the menu's item does if chosen now; nil while the last walkthrough is being written.
    var offer: ShowOffer? {
        switch take.phase {
        case .recording: .finish(take.number)
        case .starting: .cancel(take.number)
        case .finalizing: nil
        case .idle, .permission, .ready, .cancelled, .failed: .start
        }
    }

    /// Does what the item said when the menu opened, or nothing when that is over: a recording that failed meanwhile
    /// isn't started again by Finish.
    func accept(_ offer: ShowOffer) {
        switch offer {
        case .start: if !take.isBusy { begin() }
        case .cancel(let number): if take.number == number { discard() }
        case .finish(let number): if take.number == number, take.phase == .recording { stop() }
        }
    }

    func perform(_ command: ShowCommand) {
        switch command {
        case .mark: mark()
        case .discard: discard()
        }
    }

    func mark() {
        guard let number = take.mark() else { return }
        capture?.mark(number)
        drop.marked(number)
    }

    /// Throws away what is recording or being written.
    func discard() {
        guard take.discard() else { return }
        letGo()
        update(.cancelled)
    }

    var canCopyAgain: Bool { last != nil && !take.isBusy }

    /// Copies the last walkthrough's handoff over whatever the clipboard has, as it was asked to. The text is made again,
    /// since the video may have expired.
    func copyAgain() {
        guard let last, canCopyAgain else { return }
        let number = take.number
        Task {
            let handoff: String?, isGone: Bool
            do { handoff = try await recall(last.id); isGone = handoff == nil } catch { (handoff, isGone) = (nil, false) }
            // A newer walkthrough started meanwhile: its own handoff comes.
            guard !ended, take.number == number, self.last == last else { return }
            if isGone { self.last = nil }
            let copied = handoff.map(copy) ?? false
            // Another feature may have the capsule: the copy was still made.
            guard claim() else { return }
            if isGone { update(.gone) } else { tell(last, copied: copied) }
        }
    }

    /// Does what the permission question asks for: the capsule's button, and the menu's item.
    func allow() {
        guard case .permission(let need) = take.phase else { return }
        let number = take.number
        // The system's own prompt or its settings take over from the capsule.
        drop.leave()
        Task {
            let next = await access.request(need).need
            guard take.isAsking(number), next != need else { return }
            // Another feature may have the capsule by now: the menu still offers what is left to allow.
            if let next {
                if take.needs(next, take: number), claim() { ask(next) }
            } else if take.allowed(number), claim() {
                update(.allowed)
            }
        }
    }

    /// Show lost its shortcut: a recording no key could stop now is discarded, as Dictate's is.
    func turnedOff() {
        discard()
        if take.withdraw() { drop.leave() }
    }

    /// Oops is quitting: nothing keeps recording, nothing is kept, and nothing starts again.
    func end() {
        ended = true
        _ = take.discard()
        _ = take.withdraw()
        letGo()
        arm([])
    }

    /// Gives the keyboard the commands that can be used now: again once the layout or another shortcut has changed.
    func rearm() {
        let commands: [ShowCommand] = switch take.phase {
        case .recording: [.mark, .discard]
        case .starting, .finalizing: [.discard]
        default: []
        }
        arm(commands)
    }

    private func begin() {
        guard !ended else { return }
        guard claim() else { return status(CorrectionSession.dropTaken) }
        guard let number = take.begin() else { return }
        recorded = target()
        guard let recorded else { return fail(.noDisplay, take: number) }
        if let refusal = refusal() { return fail(refusal, take: number) }
        update(.starting)
        Task { await start(on: recorded, take: number) }
    }

    private func claim() -> Bool { drop.claim(busy: { [weak self] in self?.take.isBusy == true }) }

    private func start(on target: ShowTarget, take number: Int) async {
        let need = await access.current(doubted: doubted).need
        guard take.number == number, take.phase == .starting else { return }
        doubted = false
        if let need {
            if take.needs(need, take: number) { ask(need) }
            return
        }
        let capture = makeCapture()
        self.capture = capture
        do {
            try await capture.start(on: target) { [weak self] in self?.ended($0, take: number) }
        } catch {
            return fail(error, take: number)
        }
        // Discarded while it was starting: whatever it opened since goes too.
        guard take.started(number) else { return capture.cancel() }
        loudness.start(source: capture.level)
        update(.recording)
    }

    private func ended(_ failure: ShowFailure?, take number: Int) {
        guard take.number == number else { return }
        // Gone before it was known to have started: there is nothing to keep.
        if failure != nil || take.phase == .starting { fail(failure ?? .screen, take: number) } else { finish() }
    }

    private func finish() { if take.phase == .recording { stop() } }

    /// The Mac is being locked, put to sleep or handed to someone else: a recording ends and is kept, and one that is
    /// only starting must not begin behind it.
    func leave() { if take.phase == .starting { discard() } else { finish() } }

    private func stop() {
        guard let capture, take.finish() else { return }
        let number = take.number, copies = clipboard.changeCount
        loudness.stop()
        update(.finalizing)
        Task {
            let finished: ShowFinished
            do throws(ShowFailure) { finished = try await capture.finish() } catch { return fail(error, take: number) }
            guard take.finished(number) else { return }
            self.capture = nil
            last = finished
            // What the person copied since they stopped is theirs, and stays.
            tell(finished, copied: clipboard.changeCount == copies && copy(finished.handoff))
        }
    }

    /// Once: a copy that fails isn't tried again unasked.
    private func copy(_ handoff: String) -> Bool { DictationSession.copyToClipboard(handoff, on: clipboard) }

    private func tell(_ finished: ShowFinished, copied: Bool) {
        if copied { return update(.copied(finished.shortfall)) }
        update(.ready(finished.shortfall), action: DropAction(symbol: "doc.on.doc", label: "Copy walkthrough") { [weak self] in self?.copyAgain() })
    }

    private func ask(_ need: ShowNeed) {
        update(.need(need), action: DropAction(symbol: need.symbol, label: need.action) { [weak self] in self?.allow() })
    }

    private func fail(_ failure: ShowFailure, take number: Int) {
        guard take.fail(failure, take: number) else { return }
        Self.log.notice("failed reason=\(failure.name, privacy: .public)")
        if failure == .screen { doubted = true }
        letGo()
        update(.failed(failure), action: failure.canRetry
            ? DropAction(symbol: "arrow.clockwise", label: "Try again") { [weak self] in self?.toggle() } : nil)
    }

    private func letGo() {
        loudness.stop()
        capture?.cancel(); capture = nil
    }

    private func update(_ state: ShowDropState, action: DropAction? = nil) {
        rearm()
        drop.show(state, action: action, on: recorded)
    }
}

/// What the menu offers to do with a walkthrough, and with which one.
enum ShowOffer: Equatable {
    case start, cancel(Int), finish(Int)
}
