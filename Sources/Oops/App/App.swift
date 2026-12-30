import ApplicationServices
import AppKit
import OopsCore

/// Wires the parts together: the hotkeys and the menu bar start corrections, the session runs them,
/// Settings configures them.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let preferences = Preferences()
    let testEditor = TestEditorModel()
    /// The drop and the flash over the draft, which one feature holds at a time.
    let drop = DropOwner()
    private(set) lazy var session = CorrectionSession(preferences: preferences, testEditor: testEditor, drop: drop)
    private(set) lazy var actions = makeActions()
    private(set) lazy var wheel = makeWheel()
    private(set) lazy var settings = SettingsWindow(preferences: preferences, testEditor: testEditor, session: session)
    private(set) var menuBar: MenuBar?
    let shortcuts = HyperShortcuts()
    /// Made at launch.
    private(set) var dictation: DictationSession?
    /// Keeps the dictation's microphone open while Settings asks for it.
    private var dictationReadiness: DictationReadiness?
    /// Made at launch behind its debug flag; nil otherwise.
    private(set) var show: ShowController?
    /// Removes walkthroughs past their time, for as long as Show is here.
    var showSweep: ShowSweep?
    /// Who has Escape armed: Dictate, an agent run, or both.
    var escapes = EscapeChords()

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show()
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        zenCompanion = ZenCompanionBridge()
        #endif
        NSApp.setActivationPolicy(.accessory)
        CommandKeys.shared.observe()
        // A previous run that crashed mid-correction may have left a Chromium app's switch on.
        session.editor.switches.restoreAll()
        // Agent run folders a crash or a forced quit left behind.
        DispatchQueue.global(qos: .utility).async { ClaudeAgentFolder.sweep(ClaudeAgentEnvironment.live.runs) }
        quitOnSIGTERM()
        DictationCleanupMode.migrate()
        configureMainMenu()
        menuBar = MenuBar(preferences: preferences, session: session, dictation: { [weak self] in self?.dictation },
                          openSettings: { [weak self] in self?.settings.show() }, quit: { [weak self] in self?.quit() })
        menuBar?.chooseAction = { [weak self] in self?.wheel.shortcut() }
        session.openSettings = { [weak self] in self?.settings.show() }
        session.retryInTry = { [weak self] in self?.correctInTry() }
        session.activeTry = { [weak self] in
            guard let self else { return nil }
            return self.settings.tryIsActive ? self.testEditor : OnboardingWindow.shared.activeTry
        }
        testEditor.onCorrect = { [weak self] in self?.correctInTry() }
        wireActionsTry()
        testEditor.onRestore = { [weak self] in self?.restoreInTry() }
        testEditor.onOpenSettings = { [weak self] in self?.preferences.providers.wantsProvidersPage = true }
        dictation = makeDictation()
        show = makeShow()
        dictationReadiness = dictation?.recorder.map { DictationReadiness(recorder: $0) }
        // Fix runs on its press; its release ends nothing. Dictate hears both, at the instants they happened,
        // and Escape while it records.
        shortcuts.invoke = { [weak self] action, phase, instant in
            // Any other shortcut means the person moved on: an open wheel steps aside first.
            // Only with an Actions shortcut, the only way the wheel opens, so Fix and Dictate never build the Actions session.
            if phase == .pressed, action != .actions, ShortcutSettings.shared.shortcut(.actions) != nil { self?.wheel.yield() }
            switch (action, phase) {
            case (.correct, .pressed): self?.session.correct()
            case (.correct, .released): break
            case (.actions, .pressed): self?.actionsShortcut()
            case (.actions, .released): break
            case (.show, .pressed): self?.show?.toggle()
            case (.show, .released): break
            case (.dictate, _): self?.dictation?.shortcut(phase, at: instant.capture, now: instant.clock)
            case (.dictateAndCleanUp, _): self?.dictation?.shortcut(phase, at: instant.capture, now: instant.clock, cleanUp: true)
            }
        }
        shortcuts.cancel = { [weak self] in self?.escapePressed() }
        shortcuts.registrationFailed = { [weak self] message in self?.preferences.status = message }
        do { try shortcuts.register() } catch { preferences.status = error.localizedDescription }
        warmUpDictation()
        // Onboarding asks for Accessibility in its own step; closed without it (skipped), Settings asks. Updates
        // wait for the first onboarding to end too, so nothing goes out before the person has chosen anything.
        OnboardingWindow.shared.onClose = { [weak self] in
            Updates.shared.start()
            if !AccessibilityPermission.granted { self?.settings.show() }
        }
        OnboardingWindow.shared.preferences = preferences
        OnboardingWindow.shared.menuBar = menuBar
        if !OnboardingWindow.finished {
            OnboardingWindow.shared.show()
        } else {
            Updates.shared.start()
            if !AccessibilityPermission.granted { settings.show() }
            // Someone who set Oops up before a feature existed hears of it once, after the menu bar has settled.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in NewFeatures.announce(under: self?.menuBar) }
        }
        #if DEBUG
        installDebugHooks()
        #endif
    }

    /// Nothing Oops started outlives it: Claude Code processes (an agent run's too, whose held answer goes with it), Chromium accessibility switches and the speech
    /// model, which `exit` must not find loaded.
    func applicationWillTerminate(_ notification: Notification) {
        ClaudeCode.endRunningProcesses()
        ClaudeAgent.endRunningProcesses()
        ClaudeCodeSignIn.cancel()
        show?.end()
        session.editor.settle(timeout: 1)
        session.editor.switches.restoreAll()
        // A stuck load or transcription would hang quit, logout and updates, which is worse than any crash. Past
        // the wait the model is still loaded, so exit's static destructors would abort: end without running them.
        // Everything above has already run, and nothing Oops keeps relies on them.
        if !DictationEngineProvider.shutDown() { _exit(0) }
    }

    /// `pkill` and logout send SIGTERM, which would skip `applicationWillTerminate`: quit properly instead.
    private func quitOnSIGTERM() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        sigterm = source
    }
    private var sigterm: DispatchSourceSignal?
    #if DEBUG
    private var zenCompanion: ZenCompanionBridge?
    #endif

    /// Try's Fix and Restore buttons act on Try's own draft.
    func correctInTry() { Task { await settings.focusTry(); session.correct(inTryOnly: true) } }
    func restoreInTry() { Task { await settings.focusTry(); session.revert() } }

    /// NSTextView's standard Command-V and undo routing depends on an Edit menu, even in this accessory
    /// app's own window.
    private func configureMainMenu() {
        let main = NSMenu()
        let appMenu = NSMenu(title: "Oops")
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Quit Oops", action: #selector(quitApp), keyEquivalent: "q").target = self
        main.addItem(withTitle: "Oops", action: nil, keyEquivalent: "").submenu = appMenu
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = AppMenus.edit()
        NSApp.mainMenu = main
    }

    @objc private func openSettings() { settings.show() }
    @objc private func quitApp() { quit() }
    private func quit() { session.cancel(); shortcuts.unregister(); NSApp.terminate(nil) }
}

@main enum OopsMain {
    @MainActor static func main() {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == CodexLogin.argument {
            CodexLogin.run(executable: CommandLine.arguments[2])
        }
        if DebugFlags.show, CommandLine.arguments.contains(ShowScreenProbe.argument) { ShowScreenProbe.answer() }
        signal(SIGPIPE, SIG_IGN)
        KeychainPrompts.disallow()
        // Tooltips carry the explanations Settings no longer prints (the ⓘ marks): half a second,
        // sooner than AppKit's default but not on a pass of the pointer.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 500])
        let app = NSApplication.shared
        #if DEBUG
        if let directory = DebugFlags.brandSnapshots { BrandSnapshots.render(to: directory); exit(0) }
        if let directory = DebugFlags.helloSnapshots { HelloSnapshots.render(to: directory); exit(0) }
        if let directory = DebugFlags.gradientSnapshots { GradientSnapshots.render(to: directory); exit(0) }
        if let directory = DebugFlags.setupSnapshots { SetupSnapshots.render(to: directory); exit(0) }
        if let directory = DebugFlags.settingsSnapshots { SettingsSnapshots.render(to: directory); exit(0) }
        if let kind = DebugFlags.dictationDropProbe {
            let probe = DictationDropProbe()
            DispatchQueue.main.async { probe.show(kind) }
            withExtendedLifetime(probe) { app.run() }; return
        }
        if DebugFlags.dictationDropLab {
            let lab = DictationDropLab()
            DispatchQueue.main.async { lab.show() }
            withExtendedLifetime(lab) { app.run() }; return
        }
        if DebugFlags.brandReview, DebugFlags.capsuleReview {
            let review = BrandCapsuleReview()
            DispatchQueue.main.async { review.show() }
            withExtendedLifetime(review) { app.run() }; return
        }
        if DebugFlags.brandReview, DebugFlags.iconReview {
            let review = BrandIconReview()
            DispatchQueue.main.async { review.show() }
            withExtendedLifetime(review) { app.run() }; return
        }
        if DebugFlags.brandReview, DebugFlags.openSettings {
            let preferences = Preferences(), editor = TestEditorModel()
            // Only a state preview: the isolated review never edits text or calls a provider.
            editor.onCorrect = { [weak editor] in
                guard let editor else { return }
                if editor.isWorking { editor.cancelled(); editor.busy = false; return }
                editor.began(); editor.busy = true
                Task {
                    try? await Task.sleep(for: .seconds(1.8))
                    guard editor.isWorking else { return }
                    editor.busy = false; editor.alreadyClear(seconds: 1.8)
                }
            }
            let settings = SettingsWindow(preferences: preferences, testEditor: editor, session: nil)
            DispatchQueue.main.async { settings.show() }
            withExtendedLifetime(settings) { app.run() }; return
        }
        // Onboarding alone, for a look without a second full Oops (hotkeys, menu bar, switch recovery).
        if DebugFlags.helloOnly {
            AppMenus.installReview()
            OnboardingWindow.shared.onClose = { NSApp.terminate(nil) }
            DispatchQueue.main.async {
                if let feature = DebugFlags.newFeatureCard.flatMap(OnboardingFeature.init(rawValue:)) {
                    NewFeatures.announce(under: nil, feature: feature, saves: false)
                } else {
                    OnboardingWindow.shared.show()
                }
            }
            app.run(); return
        }
        #endif
        // The update test's copy runs the updater alone: no shortcuts, menu bar, Keychain or windows.
        if Updates.isHarness { Updates.shared.runHarness(); app.run(); return }
        let delegate = AppDelegate(); app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

extension NSApplication {
    /// Settings and onboarding make Oops a regular app (Dock, Command-Tab) while they're open; it goes
    /// back to the menu bar only when the last of them closes, not when either one does.
    /// A regular app (Dock icon, Command-Tab) while a window is open. The Dock reloads the bundle's icon, light
    /// whatever the theme, each time the app joins it, so the themed one is set again after.
    func enterDock() {
        setActivationPolicy(.regular)
        DockIcon.refresh()
    }

    func leaveDockUnlessOtherWindows(than closing: NSWindow) {
        guard !windows.contains(where: { $0 !== closing && $0.isVisible && $0.styleMask.contains(.titled) }) else { return }
        setActivationPolicy(.accessory)
        DockIcon.releaseWhenAccessory()
    }
}
