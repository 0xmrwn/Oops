import AppKit
import OopsCore

extension AppDelegate {
    /// Show, which does nothing until it is given a shortcut.
    func makeShow() -> ShowController {
        let setup = ShowSetup.current, store = ShowStore(root: setup.root, documents: ShowDocuments.write)
        let loudness = DictationLoudnessFeed(), hotkeys = ShowHotkeys()
        // Before the first cleanup, which goes by what was chosen.
        ShowLibrary.shared.open(store, access: setup.access, clipboard: setup.clipboard, isTest: setup.isTest)
        showSweep = ShowSweep(store: store) { _ in Task { @MainActor in ShowLibrary.shared.changed() } }
        let show = ShowController(
            access: setup.access, target: setup.target,
            refusal: {
                if setup.isScripted { return nil }
                let app = NSWorkspace.shared.frontmostApplication
                return Self.showRefusal(bundleID: app?.bundleIdentifier, turnedOff: AppScope.current)
            },
            makeCapture: { [weak self] in
                let capture = setup.makeCapture(store) { try await self?.narration($0) }
                (capture as? ShowWalkthrough)?.published = { ShowLibrary.shared.changed() }
                return capture
            },
            drop: ShowDropOwner(owner: drop, loudness: loudness) { setup.mouse() }, loudness: loudness,
            arm: { if !setup.isScripted { hotkeys.arm(ShowCommand.free($0, taken: ShowCommand.taken)) } }, status: { [weak self] in self?.preferences.status = $0 },
            clipboard: setup.clipboard, recall: { try await setup.recall(store, $0) }
        )
        hotkeys.pressed = { [weak show] in show?.perform($0) }
        menuBar?.show = { [weak show] in show }
        // Its chords follow the shortcuts': a change of layout moves them, and Settings recording one silences them.
        // The shortcut is Show's switch, so a walkthrough under way ends with it.
        shortcuts.rebound = { [weak show] live in
            hotkeys.isSuspended = !live
            guard live, let show else { return }
            if ShortcutSettings.shared.shortcut(.show) == nil { show.turnedOff() } else { show.rearm() }
        }
        keepWhenLeaving(show)
        setup.run(show)
        return show
    }

    /// Why Show leaves the app in front alone: a password manager, or one Oops is turned off in. A terminal, which Fix
    /// can't correct in, can be shown.
    static func showRefusal(bundleID: String?, turnedOff: Set<String>) -> ShowFailure? {
        guard let bundleID else { return nil }
        if EditorApplicationPolicy.denied(for: .dictate).contains(bundleID) { return .appDenied }
        return turnedOff.contains(bundleID) ? .turnedOff(TurnedOffApp(name: AppScope.name(bundleID), bundleID: bundleID)) : nil
    }

    /// The words of a walkthrough's voice, from a model on this Mac; nil without one.
    private func narration(_ samples: [Float]) async throws -> SpeechTranscription? {
        guard let dictation, let model = preferences.providers.narrationModel(.shared, chosen: ShowLibrary.shared.model, override: DebugFlags.dictationModel, entries: VocabularyStore.shared.entries)
        else { return nil }
        return try await dictation.narration(samples, model: model.file, language: model.language, vocabulary: model.vocabulary)
    }

    /// A Mac being locked, put to sleep or handed to someone else ends the recording and keeps it.
    private func keepWhenLeaving(_ show: ShowController) {
        let finish: @Sendable (Notification) -> Void = { [weak show] _ in MainActor.assumeIsolated { show?.leave() } }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main, using: finish)
        }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: finish)
    }
}
