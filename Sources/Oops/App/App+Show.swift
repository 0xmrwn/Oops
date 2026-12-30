import AppKit
import OopsCore

extension AppDelegate {
    /// Show, behind its debug flag. What records is a rehearsal until the real capture is in.
    func makeShow() -> ShowController? {
        #if DEBUG
        guard DebugFlags.show else { return nil }
        let loudness = DictationLoudnessFeed(), hotkeys = ShowHotkeys()
        let access: any ShowAccessSource = DebugFlags.showAccess.flatMap(ShowRehearsedAccess.init) ?? ShowSystemAccess()
        let show = ShowController(
            access: access, target: ShowTarget.underPointer,
            refusal: {
                let app = NSWorkspace.shared.frontmostApplication
                return Self.showRefusal(bundleID: app?.bundleIdentifier, turnedOff: AppScope.current)
            },
            makeCapture: { ShowRehearsal(failing: DebugFlags.showFails) }, drop: ShowDropOwner(owner: drop, loudness: loudness), loudness: loudness,
            arm: { hotkeys.arm(ShowCommand.free($0, taken: ShowCommand.taken)) }, status: { [weak self] in self?.preferences.status = $0 }
        )
        hotkeys.pressed = { [weak show] in show?.perform($0) }
        menuBar?.show = { [weak show] in show }
        endWithShortcut(show)
        return show
        #else
        return nil
        #endif
    }

    /// Why Show leaves the app in front alone: a password manager, or one Oops is turned off in. A terminal, which Fix
    /// can't correct in, can be shown.
    static func showRefusal(bundleID: String?, turnedOff: Set<String>) -> ShowFailure? {
        guard let bundleID else { return nil }
        if EditorApplicationPolicy.denied(for: .dictate).contains(bundleID) { return .appDenied }
        return turnedOff.contains(bundleID) ? .turnedOff(TurnedOffApp(name: AppScope.name(bundleID), bundleID: bundleID)) : nil
    }

    /// The shortcut is Show's switch: a walkthrough under way ends with it.
    private func endWithShortcut(_ show: ShowController) {
        withObservationTracking {
            if ShortcutSettings.shared.shortcut(.show) == nil { show.turnedOff() }
        } onChange: { [weak self, weak show] in
            Task { @MainActor in if let show { self?.endWithShortcut(show) } }
        }
    }
}
