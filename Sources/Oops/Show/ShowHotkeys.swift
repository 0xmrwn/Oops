import Carbon
import OopsCore
import OSLog

/// Show's commands as global hotkeys, apart from the shortcuts of `HyperShortcuts`: registered while a walkthrough is
/// at work and gone after it, without touching the others. Registered, a chord never reaches the app in front.
@MainActor final class ShowHotkeys {
    private static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")
    private nonisolated static let signature: OSType = 0x53484F57
    /// Told once per press, however long the keys are held.
    var pressed: ((ShowCommand) -> Void)?
    private var handler: EventHandlerRef?
    private var refs: [ShowCommand: EventHotKeyRef] = [:]
    private var chords: [ShowCommand: Shortcut] = [:]
    private var wanted: [ShowCommand: Shortcut] = [:]
    /// Nothing is registered while it is set, as while Settings records a shortcut; what is wanted comes back after.
    var isSuspended = false { didSet { if isSuspended != oldValue { apply() } } }
    /// The chords the system holds for Show now.
    var registered: [ShowCommand: Shortcut] { chords }
    private var holds = HotkeyHolds<ShowCommand, ContinuousClock.Instant>(ShowCommand.allCases)
    private var releaseWatch: Task<Void, Never>?

    /// Registers exactly `wanted`. A command that stays keeps its registration, so keys held across a change of phase
    /// are still one press.
    func arm(_ wanted: [ShowCommand: Shortcut]) { self.wanted = wanted; apply() }

    private func apply() {
        let wanted = isSuspended ? [:] : wanted
        for (command, ref) in refs where wanted[command] != chords[command] {
            UnregisterEventHotKey(ref)
            refs[command] = nil; chords[command] = nil
            // Its release will not come: the next press is a new one.
            if let identity = holds.router.identity(of: command) { _ = holds.route(identity: identity, pressed: false, at: .now) }
        }
        if !wanted.isEmpty, handler == nil { install() }
        for (command, chord) in wanted where refs[command] == nil {
            guard let identity = holds.router.identity(of: command) else { continue }
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(chord.keyCode, chord.modifiers, EventHotKeyID(signature: Self.signature, id: identity),
                                             GetEventDispatcherTarget(), 0, &ref)
            Self.log.notice("register command=\(command.rawValue, privacy: .public) status=\(status, privacy: .public)")
            if status == noErr, let ref { refs[command] = ref; chords[command] = chord }
        }
        if wanted.isEmpty, let handler {
            RemoveEventHandler(handler); self.handler = nil
            releaseWatch?.cancel(); releaseWatch = nil
        }
    }

    private func install() {
        var specs = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            // Not Show's: on to the shortcuts' own handler.
            guard id.signature == ShowHotkeys.signature else { return OSStatus(eventNotHandledErr) }
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed), identity = id.id, instant = ContinuousClock.now
            let owner = Unmanaged<ShowHotkeys>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { owner.deliver(identity, down: down, at: instant) }
            return noErr
        }, specs.count, &specs, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private func deliver(_ identity: UInt32, down: Bool, at instant: ContinuousClock.Instant) {
        // A press on its way as its chord was let go is nobody's.
        guard let command = holds.router.action(for: identity), refs[command] != nil else { return }
        for told in holds.route(identity: identity, pressed: down, at: instant) where told.event.phase == .pressed {
            pressed?(told.event.action)
        }
        if holds.isWatching, releaseWatch == nil { watchReleases() }
    }

    /// Another app can swallow a key-up: the chord would then read as held for good, and its next press as a repeat.
    private func watchReleases() {
        releaseWatch = Task { [weak self] in
            while let self, self.holds.isWatching {
                _ = self.holds.sample(at: .now) { [chords = self.chords] command in
                    chords[command].map { (CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0.keyCode)),
                                           CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0.keyCode))) }
                }
                try? await Task.sleep(for: MissedRelease<ContinuousClock.Instant>.interval)
                if Task.isCancelled { return }
            }
            self?.releaseWatch = nil
        }
    }
}
