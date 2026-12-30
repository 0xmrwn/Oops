import AppKit
@testable import Oops
import OopsCore
import Testing

/// A walkthrough from its shortcut to each of its ends, against a capture whose every answer the test gives.
@MainActor struct ShowControllerTests {
    @Test func `the shortcut starts and stops, with the marks made between`() async throws {
        let bench = ShowBench()
        try await bench.record()
        #expect(bench.armed == [.mark, .discard])
        bench.show.perform(.mark); bench.show.perform(.mark)
        #expect(bench.drop.marks == [1, 2])
        #expect(bench.capture.marked == [1, 2])

        bench.show.toggle()
        #expect(bench.show.take.phase == .finalizing)
        #expect(bench.armed == [.discard], "nothing left to mark")
        try await until { bench.capture.finishing }
        bench.capture.finish(nil)
        try await until { bench.show.take.phase == .ready }
        #expect(bench.drop.states == [.starting, .recording, .finalizing, .copied(nil)])
        #expect(bench.armed.isEmpty, "the chords are the front app's again")
        #expect(bench.drop.holder?() == false)
        #expect(bench.capture.cancelled == 0)
    }

    @Test func `a second press before anything records takes the first one back`() async {
        let bench = ShowBench()
        bench.show.toggle(); bench.show.toggle()
        #expect(bench.show.take.phase == .cancelled)
        await settle()
        #expect(bench.captures.isEmpty, "the capture was never made")
        #expect(bench.armed.isEmpty)
    }

    @Test func `a capture that starts after its discard is stopped and never shown`() async throws {
        let bench = ShowBench()
        bench.show.toggle()
        try await until { bench.captures.first?.starting == true }
        bench.show.discard()
        #expect(bench.capture.cancelled == 1)
        bench.capture.start(nil)
        try await until { bench.capture.cancelled == 2 }
        #expect(bench.show.take.phase == .cancelled)
        #expect(!bench.drop.states.contains(.recording))
    }

    @Test func `presses while the last one is being written do nothing`() async throws {
        let bench = ShowBench()
        try await bench.record()
        bench.show.toggle(); bench.show.toggle(); bench.show.toggle()
        #expect(bench.show.take.phase == .finalizing)
        #expect(bench.captures.count == 1)
        #expect(bench.drop.states == [.starting, .recording, .finalizing])
    }

    @Test func `the menu does what it said when it opened, or nothing`() async throws {
        let bench = ShowBench()
        #expect(bench.show.offer == .start)
        bench.show.accept(.start)
        let cancel = try #require(bench.show.offer)
        #expect(cancel == .cancel(1))
        try await until { bench.captures.first?.starting == true }
        bench.capture.start(nil)
        try await until { bench.show.take.phase == .recording }
        bench.show.accept(.start)
        #expect(bench.show.take.phase == .recording && bench.captures.count == 1)
        let finish = try #require(bench.show.offer)
        bench.show.accept(cancel)
        #expect(bench.show.take.phase == .cancelled, "it began recording while the menu was open")
        bench.show.accept(finish)
        #expect(bench.show.take.phase == .cancelled, "nothing is left to finish, and nothing starts")
        try await bench.record()
        bench.show.accept(finish)
        #expect(bench.show.take.phase == .recording, "that was another walkthrough")
        bench.show.accept(.finish(2))
        #expect(bench.show.take.phase == .finalizing && bench.show.offer == nil)
    }

    @Test func `a walkthrough discarded while it is written never becomes ready`() async throws {
        let bench = ShowBench()
        try await bench.record()
        bench.show.toggle()
        try await until { bench.capture.finishing }
        bench.show.perform(.discard)
        #expect(bench.capture.cancelled == 1)
        #expect(bench.armed.isEmpty)
        bench.capture.finish(nil)
        await settle()
        #expect(bench.show.take.phase == .cancelled)
        #expect(!bench.drop.states.contains { $0.isReady })
    }

    @Test func `one that lacks something is ready and says what`() async throws {
        let bench = ShowBench()
        try await bench.record()
        bench.capture.shortfall = .transcript
        bench.show.toggle()
        try await until { bench.capture.finishing }
        bench.capture.finish(nil)
        try await until { bench.show.take.phase == .ready }
        #expect(bench.drop.states.last == .copied(.transcript))
        #expect(bench.drop.states.last?.text(marks: 0) == "Copied, without a transcript")
    }

    @Test func `the last one's late answers leave the next one alone`() async throws {
        let bench = ShowBench()
        try await bench.record()
        let first = bench.capture
        bench.show.discard()
        try await bench.record()
        first.ended?(.screen); first.ended?(nil)
        #expect(bench.show.take.phase == .recording)
        #expect(bench.capture !== first)
        #expect(bench.capture.cancelled == 0)
    }

    @Test func `a capture that fails is let go, says so and offers another try`() async throws {
        let bench = ShowBench()
        try await bench.record()
        bench.capture.ended?(.screen)
        #expect(bench.show.take.phase == .failed(.screen))
        #expect(bench.capture.cancelled == 1)
        #expect(bench.armed.isEmpty)
        let retry = try #require(bench.drop.action)
        retry.perform()
        try await until { bench.captures.count == 2 }
        #expect(bench.access.doubts == [false, true], "a refusal asks macOS again whether the screen is still allowed")
    }

    @Test func `a display that goes away, or a Mac that locks, keeps what was recorded`() async throws {
        let unplugged = ShowBench(), locked = ShowBench()
        locked.show.leave()
        #expect(locked.show.take.phase == .idle, "nothing to finish")
        for bench in [unplugged, locked] { try await bench.record() }
        unplugged.capture.ended?(nil)
        locked.show.leave()
        for bench in [unplugged, locked] {
            #expect(bench.show.take.phase == .finalizing)
            try await until { bench.capture.finishing }
            bench.capture.finish(nil)
            try await until { bench.show.take.phase == .ready }
        }
    }

    @Test func `a Mac that locks, or a display that goes away, during the start leaves nothing recording`() async throws {
        let unplugged = ShowBench(), locked = ShowBench()
        for bench in [unplugged, locked] {
            bench.show.toggle()
            try await until { bench.captures.first?.starting == true }
        }
        unplugged.capture.ended?(nil)
        locked.show.leave()
        #expect(unplugged.show.take.phase == .failed(.screen))
        #expect(locked.show.take.phase == .cancelled)
        for bench in [unplugged, locked] {
            bench.capture.start(nil)
            try await until { bench.capture.cancelled == 2 }
            #expect(!bench.drop.states.contains(.recording))
        }
    }

    @Test func `a start or a file that fails is a failure, not a walkthrough`() async throws {
        let bench = ShowBench()
        bench.show.toggle()
        try await until { bench.captures.first?.starting == true }
        bench.capture.start(.microphone)
        try await until { bench.show.take.phase == .failed(.microphone) }

        try await bench.record()
        bench.show.toggle()
        try await until { bench.capture.finishing }
        bench.capture.finish(.saving)
        try await until { bench.show.take.phase == .failed(.saving) }
        #expect(!bench.drop.states.contains { $0.isReady })
    }

    @Test func `losing its shortcut or quitting ends a recording`() async throws {
        let off = ShowBench()
        try await off.record()
        off.show.turnedOff()
        #expect(off.show.take.phase == .cancelled)
        #expect(off.capture.cancelled == 1)
        #expect(off.armed.isEmpty)

        let quit = ShowBench()
        try await quit.record()
        quit.show.end()
        #expect(quit.capture.cancelled == 1)
        #expect(quit.armed.isEmpty)
        quit.show.toggle()
        await settle()
        #expect(quit.captures.count == 1, "nothing starts on the way out")
    }

    @Test func `another feature's drop refuses it and hears nothing of it`() async {
        let bench = ShowBench()
        bench.drop.free = false
        bench.show.toggle()
        await settle()
        #expect(bench.show.take.phase == .idle)
        #expect(bench.statuses == [CorrectionSession.dropTaken])
        #expect(bench.drop.states.isEmpty)
        #expect(bench.captures.isEmpty)
    }

    @Test func `it holds the drop from the press until the file is written`() async throws {
        let bench = ShowBench()
        bench.show.toggle()
        #expect(bench.drop.holder?() == true)
        try await bench.started()
        #expect(bench.drop.holder?() == true)
        bench.show.toggle()
        #expect(bench.drop.holder?() == true)
        bench.show.discard()
        #expect(bench.drop.holder?() == false)
    }

    @Test func `what isn't allowed is asked for in turn, and nothing records until the next press`() async throws {
        let bench = ShowBench()
        bench.access.access = ShowAccess(screen: .off, microphone: .undetermined)
        bench.show.toggle()
        try await until { bench.show.take.phase == .permission(.screen) }
        #expect(bench.drop.holder?() == false)
        #expect(bench.armed.isEmpty)

        bench.access.answers = [ShowAccess(screen: .granted, microphone: .undetermined), ShowAccess(screen: .granted, microphone: .granted)]
        bench.drop.action?.perform()
        try await until { bench.show.take.phase == .permission(.microphone) }
        bench.show.allow()
        try await until { bench.drop.states.last == .allowed }
        #expect(bench.access.requests == [.screen, .microphone])
        #expect(bench.captures.isEmpty)
        try await bench.record()
    }

    @Test func `an answer that comes while another feature has the drop says nothing there`() async throws {
        let bench = ShowBench()
        bench.access.access = ShowAccess(screen: .off, microphone: .undetermined)
        bench.show.toggle()
        try await until { bench.show.take.phase == .permission(.screen) }
        bench.drop.free = false
        bench.access.answers = [ShowAccess(screen: .granted, microphone: .undetermined), ShowAccess(screen: .granted, microphone: .granted)]
        bench.show.allow()
        try await until { bench.show.take.phase == .permission(.microphone) }
        bench.show.allow()
        try await until { bench.show.take.phase == .idle }
        #expect(bench.drop.states == [.starting, .need(.screen)])
    }

    @Test func `an answer that comes once Show is off changes nothing`() async throws {
        let bench = ShowBench()
        bench.access.access = ShowAccess(screen: .off, microphone: .granted)
        bench.show.toggle()
        try await until { bench.show.take.phase == .permission(.screen) }
        bench.access.answers = [ShowAccess(screen: .granted, microphone: .granted)]
        bench.show.allow()
        bench.show.turnedOff()
        await settle()
        #expect(bench.access.requests == [.screen])
        #expect(bench.show.take.phase == .idle)
        #expect(bench.drop.states == [.starting, .need(.screen)])
    }

    @Test func `a refused microphone leads to its settings`() async throws {
        let bench = ShowBench()
        bench.access.access = ShowAccess(screen: .granted, microphone: .undetermined)
        bench.show.toggle()
        try await until { bench.show.take.phase == .permission(.microphone) }
        bench.access.answers = [ShowAccess(screen: .granted, microphone: .denied)]
        bench.show.allow()
        try await until { bench.show.take.phase == .permission(.microphoneSettings) }
        #expect(bench.captures.isEmpty)
    }

    @Test func `an app Oops is kept out of isn't recorded`() async throws {
        let app = TurnedOffApp(name: "Notes", bundleID: "com.apple.Notes")
        let bench = ShowBench(refusal: .turnedOff(app))
        bench.show.toggle()
        await settle()
        #expect(bench.show.take.phase == .failed(.turnedOff(app)))
        #expect(bench.drop.action == nil, "trying again would say the same")
        #expect(bench.access.doubts.isEmpty)
        #expect(bench.captures.isEmpty)

        #expect(AppDelegate.showRefusal(bundleID: "com.apple.Notes", turnedOff: []) == nil)
        #expect(AppDelegate.showRefusal(bundleID: "com.apple.Terminal", turnedOff: []) == nil, "a terminal can be shown")
        let manager = try #require(EditorApplicationPolicy.denied(for: .dictate).first)
        #expect(AppDelegate.showRefusal(bundleID: manager, turnedOff: []) == .appDenied)
        #expect(AppDelegate.showRefusal(bundleID: nil, turnedOff: []) == nil)
    }

    @Test func `no display under the pointer says so`() {
        let bench = ShowBench(target: nil)
        bench.show.toggle()
        #expect(bench.show.take.phase == .failed(.noDisplay))
        #expect(bench.captures.isEmpty)
    }
}

/// Everything around a `ShowController`, held by the test.
@MainActor final class ShowBench {
    static let target = ShowTarget(id: 1, name: "Display", display: ShowDisplay(
        bounds: ShowRect(x: 0, y: 0, width: 1440, height: 900), pixelWidth: 2880, pixelHeight: 1800
    ))
    let access = FakeShowAccess(), drop = FakeShowDrop(), clipboard = NSPasteboard.withUniqueName()
    /// What the store says of a walkthrough now, and which were asked for.
    var stored: String? = "stored handoff"
    var isStoreBusy = false
    private(set) var recalled: [String] = []
    private(set) var captures: [FakeShowCapture] = []
    private(set) var armed: Set<ShowCommand> = []
    private(set) var statuses: [String] = []
    private(set) var show: ShowController!
    var capture: FakeShowCapture { captures[captures.count - 1] }

    init(target: ShowTarget? = ShowBench.target, refusal: ShowFailure? = nil) {
        show = ShowController(access: access, target: { target }, refusal: { refusal },
                              makeCapture: { [weak self] in let capture = FakeShowCapture(); self?.captures.append(capture); return capture },
                              drop: drop, loudness: DictationLoudnessFeed(), arm: { [weak self] in self?.armed = Set($0) },
                              status: { [weak self] in self?.statuses.append($0) }, clipboard: clipboard,
                              recall: { [weak self] in
                                  self?.recalled.append($0)
                                  if self?.isStoreBusy == true { throw ShowStoreError.inUse }
                                  return self?.stored
                              })
    }

    /// Presses the shortcut and lets the capture start.
    func record() async throws {
        show.toggle()
        try await started()
    }

    func started() async throws {
        try await until { self.captures.last?.starting == true }
        capture.start(nil)
        try await until { self.show.take.phase == .recording }
    }
}

@MainActor final class FakeShowCapture: ShowCapture {
    let level: @Sendable () -> Float = { 0 }
    private(set) var cancelled = 0
    private(set) var marked: [Int] = []
    private(set) var ended: (@MainActor (ShowFailure?) -> Void)?
    private var begun: CheckedContinuation<ShowFailure?, Never>?, written: CheckedContinuation<ShowFailure?, Never>?
    /// What a finished walkthrough lacks.
    var shortfall: ShowShortfall?
    var starting: Bool { begun != nil }
    var finishing: Bool { written != nil }

    func start(_ failure: ShowFailure?) { begun?.resume(returning: failure); begun = nil }
    func finish(_ failure: ShowFailure?) { written?.resume(returning: failure); written = nil }

    func start(on _: ShowTarget, ended: @escaping @MainActor (ShowFailure?) -> Void) async throws(ShowFailure) {
        self.ended = ended
        if let failure = await withCheckedContinuation({ begun = $0 }) { throw failure }
    }

    func finish() async throws(ShowFailure) -> ShowFinished {
        if let failure = await withCheckedContinuation({ written = $0 }) { throw failure }
        return ShowFinished(id: "walkthrough", shortfall: shortfall, handoff: "handoff")
    }

    func mark(_ number: Int) { marked.append(number) }
    func cancel() { cancelled += 1 }
}

@MainActor final class FakeShowAccess: ShowAccessSource {
    var access = ShowAccess(screen: .granted, microphone: .granted)
    /// What each request in turn leads to; none leaves the access as it is.
    var answers: [ShowAccess] = []
    private(set) var doubts: [Bool] = []
    private(set) var requests: [ShowNeed] = []

    func current(doubted: Bool) async -> ShowAccess { doubts.append(doubted); return access }
    func request(_ need: ShowNeed) async -> ShowAccess {
        requests.append(need)
        if !answers.isEmpty { access = answers.removeFirst() }
        return access
    }
}

@MainActor final class FakeShowDrop: ShowDrop {
    var free = true
    private(set) var states: [ShowDropState] = []
    private(set) var marks: [Int] = []
    private(set) var action: DropAction?
    /// Whether the walkthrough holds the drop.
    private(set) var holder: (() -> Bool)?

    func claim(busy: @escaping () -> Bool) -> Bool {
        if free { holder = busy }
        return free
    }

    func show(_ state: ShowDropState, action: DropAction?, on _: ShowTarget?) { states.append(state); self.action = action }
    func marked(_ count: Int) { marks.append(count) }
    func leave() {}
}

@MainActor func until(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(3)
    while !condition() {
        try #require(ContinuousClock.now < deadline, "timed out")
        try await Task.sleep(for: .milliseconds(5))
    }
}

/// Lets whatever was started run out.
@MainActor func settle() async { try? await Task.sleep(for: .milliseconds(60)) }
