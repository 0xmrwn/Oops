/// What macOS lets Show record, as read when a walkthrough is asked for. Reading it never asks for anything.
public struct ShowAccess: Equatable, Sendable {
    public enum Screen: Equatable, Sendable {
        case granted
        /// Never allowed, or turned off since: macOS doesn't say which.
        case off
        /// Allowed while Oops was running, which can use it only once it starts again.
        case relaunch
    }

    public enum Microphone: Equatable, Sendable { case granted, undetermined, denied }

    public var screen: Screen
    public var microphone: Microphone
    public init(screen: Screen, microphone: Microphone) { self.screen = screen; self.microphone = microphone }

    /// The first thing missing, nil when Show can record. The relaunch comes last: one covers whatever else was allowed.
    public var need: ShowNeed? {
        if screen == .off { return .screen }
        switch microphone {
        case .undetermined: return .microphone
        case .denied: return .microphoneSettings
        case .granted: return screen == .relaunch ? .relaunch : nil
        }
    }
}

/// What a person has to do before Show can record.
public enum ShowNeed: Equatable, Sendable {
    /// Allow Screen Recording.
    case screen
    /// Answer the system's question about the microphone.
    case microphone
    /// Turn the microphone back on in System Settings: once refused, the system doesn't ask again.
    case microphoneSettings
    /// Open Oops again.
    case relaunch
}

/// Why a walkthrough didn't start, or ended without anything to give.
public enum ShowFailure: Error, Equatable, Sendable {
    /// An app the person turned Oops off in was in front.
    case turnedOff(TurnedOffApp)
    /// An app Oops never works in, a password manager, was in front.
    case appDenied
    /// No display under the pointer, or it was unplugged.
    case noDisplay
    /// The screen could not be recorded, or stopped being.
    case screen
    /// No microphone, or it stopped.
    case microphone
    /// The recording could not be written.
    case saving

    /// Whether the same press could work a moment later.
    public var canRetry: Bool {
        switch self {
        case .turnedOff, .appDenied: false
        case .noDisplay, .screen, .microphone, .saving: true
        }
    }
}
