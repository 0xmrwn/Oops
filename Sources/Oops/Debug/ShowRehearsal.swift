#if DEBUG
import AppKit
import OopsCore

/// Debug builds only: a capture that records nothing and opens nothing. It takes as long as a real one to start and to
/// write, speaks with the synthetic voice, and fails where `-DebugShowFails` says.
@MainActor final class ShowRehearsal: ShowCapture {
    /// Where a rehearsal copies: never over what the person copied.
    static let clipboard = NSPasteboard(name: NSPasteboard.Name("dev.0xmrwn.oops.show-rehearsal"))
    static let folder = FileManager.default.temporaryDirectory.appending(path: "oops-show-rehearsal", directoryHint: .isDirectory)
    static let handoff = "This was a rehearsal: nothing was recorded."
    private let failing: String?
    private var ending: Task<Void, Never>?

    init(failing: String?) { self.failing = failing }

    let level: @Sendable () -> Float = {
        let start = Date().timeIntervalSinceReferenceDate
        return {
            let level = SyntheticLoudness.level(at: Date().timeIntervalSinceReferenceDate - start)
            guard level > 0 else { return 0 }
            return pow(10, (DictationLoudness.floorDBFS + level * (DictationLoudness.ceilingDBFS - DictationLoudness.floorDBFS)) / 20)
        }
    }()

    func start(on target: ShowTarget, ended: @escaping @MainActor (ShowFailure?) -> Void) async throws(ShowFailure) {
        try? await Task.sleep(for: .milliseconds(350))
        if failing == "start" { throw .screen }
        guard failing == "recording" else { return }
        ending = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { ended(.screen) }
        }
    }

    func mark(_: Int) {}

    func finish() async throws(ShowFailure) -> ShowFinished {
        ending?.cancel()
        try? await Task.sleep(for: .milliseconds(1200))
        if failing == "saving" { throw .saving }
        return ShowFinished(id: "rehearsal", shortfall: failing == "transcript" ? .transcript : nil, handoff: Self.handoff)
    }

    func cancel() { ending?.cancel() }
}

/// Debug builds only: the access `-DebugShowAccess` names, which asking changes to granted.
@MainActor final class ShowRehearsedAccess: ShowAccessSource {
    private var access: ShowAccess

    init?(_ name: String) {
        switch name {
        case "granted": access = ShowAccess(screen: .granted, microphone: .granted)
        case "screen": access = ShowAccess(screen: .off, microphone: .undetermined)
        case "relaunch": access = ShowAccess(screen: .relaunch, microphone: .granted)
        case "microphone": access = ShowAccess(screen: .granted, microphone: .undetermined)
        case "microphone-denied": access = ShowAccess(screen: .granted, microphone: .denied)
        default: return nil
        }
    }

    func current(doubted: Bool) async -> ShowAccess { access }

    func request(_ need: ShowNeed) async -> ShowAccess {
        switch need {
        case .screen, .relaunch: access.screen = .granted
        case .microphone, .microphoneSettings: access.microphone = .granted
        }
        return access
    }
}
#endif
