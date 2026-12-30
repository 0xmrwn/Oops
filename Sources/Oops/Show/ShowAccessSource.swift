import AppKit
import OopsCore

/// Reads and asks for what Show needs from macOS.
@MainActor protocol ShowAccessSource {
    /// Asks for nothing. `doubted`: a recording was just refused, so what macOS told Oops before may no longer hold.
    func current(doubted: Bool) async -> ShowAccess
    /// Brings up the system's prompt for `need`, or its list in System Settings, and answers with the access after it.
    func request(_ need: ShowNeed) async -> ShowAccess
}

/// What macOS says.
@MainActor struct ShowSystemAccess: ShowAccessSource {
    /// Whether the system's Screen Recording prompt has been shown: it comes up once, and after that only the list helps.
    private static let askedKey = "ShowAskedForScreen"

    func current(doubted: Bool) async -> ShowAccess {
        let microphone: ShowAccess.Microphone = switch DictationMicrophoneAccess.current {
        case .granted: .granted
        case .denied: .denied
        case .undetermined: .undetermined
        }
        return ShowAccess(screen: await screen(doubted: doubted), microphone: microphone)
    }

    func request(_ need: ShowNeed) async -> ShowAccess {
        switch need {
        case .screen:
            if UserDefaults.standard.bool(forKey: Self.askedKey) {
                open("Privacy_ScreenCapture")
            } else {
                UserDefaults.standard.set(true, forKey: Self.askedKey)
                _ = CGRequestScreenCaptureAccess()
            }
        case .microphone: _ = await DictationMicrophoneAccess.requestAccess()
        case .microphoneSettings: open("Privacy_Microphone")
        case .relaunch: Relaunch.now()
        }
        return await current(doubted: false)
    }

    private func open(_ list: String) {
        URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?" + list).map { _ = NSWorkspace.shared.open($0) }
    }

    /// macOS answers a process once and keeps that answer for its life, so access given while Oops runs shows only to
    /// a new one. Hex asks its helper for the same reason (`src/capture_host/screen_access.rs` at c9dc162).
    private func screen(doubted: Bool) async -> ShowAccess.Screen {
        let here = CGPreflightScreenCaptureAccess()
        if here, !doubted { return .granted }
        let now = await ShowScreenProbe.run()
        return now ? (here ? .granted : .relaunch) : .off
    }
}

/// A short-lived copy of Oops that says whether Oops may record the screen now. It shows nothing and asks for nothing.
enum ShowScreenProbe {
    static let argument = "--screen-access"

    /// The copy's whole life.
    static func answer() -> Never { exit(CGPreflightScreenCaptureAccess() ? 0 : 1) }

    static func run() async -> Bool {
        guard let executable = Bundle.main.executableURL else { return false }
        let process = Process()
        process.executableURL = executable
        process.arguments = [argument, "-DebugShow", "YES"]
        return await withCheckedContinuation { done in
            process.terminationHandler = { done.resume(returning: $0.terminationReason == .exit && $0.terminationStatus == 0) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                return done.resume(returning: false)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if process.isRunning { process.terminate() } }
        }
    }
}
