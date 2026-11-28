import AppKit
import OopsCore
import SwiftUI

/// Try it's wheel beat, after the others or alone: in the same chat Léa asks for a lift, and the reply Oops wrote runs
/// long. Live, the Actions shortcut opens the real wheel at the caret of a real text view, and its arrow runs the real
/// action through the Actions session on the person's provider; the step follows both from their own reports
/// (`WheelController.watch`, `ActionDropOwner.watch`) and says what really happened. Without a provider, Accessibility
/// or the shortcut, or in a run that saves nothing, it plays the beat instead: it hears the keys itself, shortens the
/// reply with an answer of its own and claims no time.
@MainActor @Observable final class ActionsTryStep {
    enum Phase: Equatable { case ready, open, working(String), done(String, seconds: Double?), restored, failed(String) }

    static let question = "Can you pick me up after work?"
    static let reply = "Sure, I can come and get you, I should be out of the office by half past six if the meeting doesn't run over, so I'd say around seven at yours"
    /// The played beat's answer.
    static let shortened = "Sure, I'll pick you up around seven."
    /// The arrows' key codes, for the cardinal places.
    static let arrows: [ActionPlace: UInt32] = [.up: 126, .right: 124, .down: 125, .left: 123]

    private(set) var phase = Phase.ready
    private(set) var isLive = false
    /// The action the beat asks for, and how many the wheel holds, read as it starts.
    private(set) var action: Action? = ActionLibrary.starters.firstRunAction
    private(set) var count = ActionLibrary.starters.actions.count
    /// The played beat's reply, lit once it is shortened, and its wheel in miniature.
    private(set) var text = ActionsTryStep.reply
    private(set) var flashed = false
    let wheel = ActionsPreviewModel()
    @ObservationIgnored let fixture = TestEditorModel()
    @ObservationIgnored let keys: ShortcutStep
    @ObservationIgnored private let preferences: Preferences?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var following: AppDelegate?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var playing: Task<Void, Never>?
    @ObservationIgnored private var deciding: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// What came before in the thread: the last beat's reply, sent.
    @ObservationIgnored var earlier: [(text: String, sent: Bool)] = []

    init(preferences: Preferences?, keys: ShortcutStep) {
        self.preferences = preferences; self.keys = keys
        fixture.keptDraft = Self.reply
    }

    var conversation: TryItStep.Conversation {
        TryItStep.Conversation(snippet: Self.question, messages: earlier.suffix(2) + [(Self.question, false)], draft: Self.reply)
    }
    var isDone: Bool {
        switch phase { case .done, .restored: true; default: false }
    }
    /// The arrow that runs `action`.
    var arrow: String? { action.flatMap { Self.arrows[$0.place] }.map(Shortcut.keyName) }

    func start() {
        guard !started else { return }
        #if DEBUG
        // Offscreen snapshots seed their own moment.
        if DebugFlags.setupSnapshots != nil { return }
        #endif
        started = true
        // Opened straight here (a new-feature card's run), the provider's state may not be read yet: wait for it, as
        // Fix's beat does, rather than play the beat for someone who is set up.
        guard let preferences, preferences.providers.selectedIsUnknown else { return begin() }
        if preferences.providers.selection.choice?.providerID == "chatgpt" { preferences.refreshChatGPT() }
        deciding = Task { [weak self] in
            var waited = 0
            while preferences.providers.selectedIsUnknown, waited < 80 { try? await Task.sleep(for: .milliseconds(25)); waited += 1 }
            guard !Task.isCancelled else { return }
            self?.begin()
        }
    }

    private func begin() {
        let delegate = NSApp.delegate as? AppDelegate
        let ready = preferences.map { AXIsProcessTrusted() && !DebugFlags.missingAccessibility && $0.providers.selectedIsReady && (try? $0.providers.backend()) != nil }
        isLive = ready == true && delegate != nil && ShortcutSettings.shared.shortcut(.actions) != nil
        if isLive, let delegate { follow(delegate) } else { play() }
        let window = NSApp.windows.first { $0.identifier == ShortcutStep.window }
        let center = NotificationCenter.default
        observers = [
            // Elsewhere the shortcut opens the wheel as usual; back here the draft has the focus again, and a played
            // beat hears the keys itself.
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.isLive == true { self?.fixture.editor?.focus() } else { ShortcutSettings.shared.pause() } }
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.isLive == false { ShortcutSettings.shared.resume() } }
            },
        ]
    }

    func stop() {
        deciding?.cancel(); deciding = nil
        // A played run cut short (the speech pill's provider detour) can't finish on return: it goes back to the
        // start, so the keys open the wheel again and Skip shows.
        if playing != nil, case .working = phase { phase = .ready; wheel.pose(open: false) }
        playing?.cancel(); playing = nil
        flashed = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        following?.wheel.watch = nil
        (following?.actions.drop as? ActionDropOwner)?.watch = nil
        following = nil
        // Only what this step still owns, as the spoken beat does.
        let owned = DictateTryStep.ownsKeys(listening: keys.isListening, mirroring: keys.isMirroring)
        if owned { keys.stop() }
        if started, owned { ShortcutSettings.shared.resume() }
        started = false
    }

    // MARK: Live

    /// The real wheel and the real run, followed from their own reports: a wheel opened in this window, and the run
    /// it starts wherever the person goes before it ends; one started elsewhere is not the step's.
    private func follow(_ delegate: AppDelegate) {
        let library = ActionLibraryModel.shared.library
        action = library.firstRunAction; count = library.actions.count
        following = delegate
        ShortcutSettings.shared.resume()
        // A registered hotkey never reaches the window: the keys light from what the hotkeys report.
        keys.mirror { false }
        let here = { NSApp.isActive && NSApp.mainWindow?.identifier == ShortcutStep.window }
        var openedHere = false, mine = false
        delegate.wheel.watch = { [weak self] open, ran in
            if open { openedHere = here() } else if ran != nil || openedHere { mine = openedHere }
            if openedHere { self?.wheel(open: open, ran: ran) }
        }
        (delegate.actions.drop as? ActionDropOwner)?.watch = { [weak self] state in if mine { self?.dropped(state) } }
        // The composer becomes the real text view with this render.
        DispatchQueue.main.async { [weak self] in self?.fixture.editor?.focus() }
    }

    private func wheel(open: Bool, ran: ActionInvocation?) {
        if open {
            if [.ready, .restored].contains(phase) || failed { set(.open) }
        } else if let ran {
            // An agent run leaves the draft where it is and shows in its own drop: the beat waits for another try.
            let runsWith = switch ran {
            case let .saved(action, _): action.runsWith
            case .typed: ActionLibraryModel.shared.library.typed
            }
            set(runsWith.kind == .model ? .working(ActionSession.name(ran)) : .ready)
        } else if phase == .open {
            set(.ready)
        }
    }

    private func dropped(_ state: ActionDropState?) {
        switch state {
        // Cancelled from the drop: the beat waits for another try, or a skip.
        case nil: if case .working = phase { set(.ready) }
        case let .working(name): set(.working(name))
        case let .done(name, seconds, _): set(.done(name, seconds: seconds))
        case let .held(reason): set(.failed(reason))
        case .restored: set(.restored)
        case let .failed(failure): set(.failed(failure.message))
        }
    }

    private var failed: Bool {
        if case .failed = phase { true } else { false }
    }

    private func set(_ next: Phase) {
        guard next != phase else { return }
        withAnimation(.spring(duration: 0.45, bounce: 0.2)) { phase = next }
    }

    // MARK: Played

    /// A run that can't be the real one: the step hears the shortcut and the arrow itself, and the wheel is drawn
    /// small beneath the reply.
    private func play() {
        keys.mirror { [weak self] in
            guard let self else { return false }
            if phase == .open { close() } else if phase == .ready { open() }
            return true
        }
        // After the mirror: keys that were still recording for the Shortcut step give the hotkeys back as they turn.
        ShortcutSettings.shared.pause()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window?.identifier == ShortcutStep.window, phase == .open else { return event }
            // The shortcut goes on to close it; the open wheel takes every other key, as the real one does.
            if Shortcut(keyCode: UInt32(event.keyCode), modifiers: Shortcut.modifiers(event.modifierFlags)) == keys.shortcut { return event }
            if event.keyCode == 53 { close() } else if !event.isARepeat, let action, UInt32(event.keyCode) == Self.arrows[action.place] { run(action) }
            return nil
        }
    }

    private func open() {
        set(.open)
        wheel.pose(open: true)
    }

    private func close() {
        set(.ready)
        wheel.pose(open: false)
    }

    private func run(_ action: Action) {
        wheel.pose(open: true, lit: action.place)
        set(.working(action.name))
        Sounds.play(.start, after: 0)
        playing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.4))
            self?.wheel.pose(open: false)
            try? await Task.sleep(for: .seconds(1.1))
            guard let self, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { text = Self.shortened; flashed = true }
            set(.done(action.name, seconds: nil))
            Sounds.play(.success, after: 0)
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: action.name + " done", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
            try? await Task.sleep(for: .seconds(ResultTiming.flash))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.6)) { flashed = false }
        }
    }

    #if DEBUG
    /// Sets a moment directly, for `-SetupSnapshots`: the played beat's composer, before or after.
    func seed(_ phase: Phase, shortened: Bool = false, open: Bool = false) {
        self.phase = phase
        text = shortened ? Self.shortened : Self.reply; flashed = shortened
        wheel.pose(open: open, lit: nil)
    }
    #endif
}

extension DictateTryStep {
    /// The spoken beat's thread, with the answer sent when there is one.
    var thread: [(text: String, sent: Bool)] {
        let said = isLive ? fixture.editor?.text ?? "" : acted
        return conversation.messages + (said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [(said, true)])
    }
}
