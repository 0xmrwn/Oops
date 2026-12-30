import AppKit
import OopsCore

extension AppDelegate {
    /// Show, behind its debug flag.
    func makeShow() -> ShowController? {
        #if DEBUG
        guard DebugFlags.show else { return nil }
        let script = ShowScript(DebugFlags.showScript)
        // A rehearsal has a folder of its own: Settings can delete what is in it.
        let folder = script?.root ?? DebugFlags.showFolder ?? (Self.isRehearsingShow ? ShowRehearsal.folder : nil)
        let store = ShowStore(root: folder ?? URL.applicationSupportDirectory.appending(path: "oops/Show", directoryHint: .isDirectory),
                              documents: ShowDocuments.write)
        let loudness = DictationLoudnessFeed(), hotkeys = ShowHotkeys()
        let access: any ShowAccessSource = DebugFlags.showAccess.flatMap(ShowRehearsedAccess.init) ?? ShowSystemAccess()
        let clipboard = script?.clipboard ?? (folder == nil ? .general : ShowRehearsal.clipboard)
        // Before the first cleanup, which goes by what was chosen.
        ShowLibrary.shared.open(store, access: access, clipboard: clipboard, isTest: folder != nil)
        showSweep = ShowSweep(store: store) { _ in Task { @MainActor in ShowLibrary.shared.changed() } }
        let show = ShowController(
            access: access, target: { script.map(\.target) ?? ShowTarget.underPointer() },
            refusal: {
                // A script records its own display, whatever the person has in front.
                if script != nil { return nil }
                let app = NSWorkspace.shared.frontmostApplication
                return Self.showRefusal(bundleID: app?.bundleIdentifier, turnedOff: AppScope.current)
            },
            makeCapture: { [weak self] in Self.makeCapture(store, script) { try await self?.narration($0) } },
            drop: ShowDropOwner(owner: drop, loudness: loudness) { script?.mouse ?? NSEvent.mouseLocation }, loudness: loudness,
            arm: { if script == nil { hotkeys.arm(ShowCommand.free($0, taken: ShowCommand.taken)) } }, status: { [weak self] in self?.preferences.status = $0 },
            clipboard: clipboard,
            recall: { id in Self.isRehearsingShow ? ShowRehearsal.handoff : try await Task.detached { try store.handoff(id) }.value }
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
        script?.run(show)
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

    #if DEBUG
    /// A forced access or failure is a rehearsal, which records nothing.
    private static var isRehearsingShow: Bool { DebugFlags.showAccess != nil || DebugFlags.showFails != nil }

    private static func makeCapture(_ store: ShowStore, _ script: ShowScript?, transcribe: @escaping ShowWalkthrough.Transcribe) -> any ShowCapture {
        if isRehearsingShow { return ShowRehearsal(failing: DebugFlags.showFails) }
        let walkthrough = script.map { script in
            ShowWalkthrough(store: store, transcribe: transcribe) {
                ShowRecorder(folder: $0, screen: ShowScreenStream(showsPointer: false), source: script.voice, pointer: ShowPointerRecorder { script.pointer })
            }
        } ?? ShowWalkthrough(store: store, transcribe: transcribe)
        walkthrough.published = { ShowLibrary.shared.changed() }
        return walkthrough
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
    #endif
}
