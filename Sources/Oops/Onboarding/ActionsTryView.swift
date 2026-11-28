import OopsCore
import SwiftUI

/// Try it's wheel beat: the same chat, Léa asking for a lift, the long reply in the composer and the Actions keys
/// beneath it; once the wheel is open, the arrow that runs the action. The title then says what really happened, and
/// one line beneath says where the actions live.
struct ActionsTryView: View {
    let step: ActionsTryStep
    let fix: TryItStep
    let next: () -> Void

    var body: some View {
        OnboardingStepLayout(height: 430) { column } primary: {
            if step.isDone { OnboardingNextButton(title: "Continue", action: next).transition(.scale(scale: 0.9).combined(with: .opacity)) }
        } skip: {
            if !step.isDone, !working { OnboardingSkipButton(action: next).transition(.opacity) }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: step.phase)
        .onAppear { step.start() }
        .onDisappear { step.stop() }
    }

    private var column: some View {
        VStack(spacing: 0) {
            Text(title).font(.system(size: failed ? 19 : 26, weight: .semibold)).monospacedDigit()
                .accessibilityAddTraits(.isHeader)
                .multilineTextAlignment(.center).lineLimit(2).frame(maxWidth: 620, minHeight: 34)
                .contentTransition(.numericText())
                .foregroundStyle(.white)
            TryItChat(step: fix, actions: step).padding(.top, 24)
            keys.frame(height: 46).padding(.top, 26)
        }
    }

    private var working: Bool {
        if case .working = step.phase { true } else { false }
    }

    private var failed: Bool {
        if case .failed = step.phase { true } else { false }
    }

    /// Shorten's own words for the action the reply was written for; another action by its name.
    private var title: String {
        let shorten = step.action.map(ActionLibrary.isShorten) ?? false
        func asked(_ name: String) -> Bool { shorten && name == step.action?.name }
        switch step.phase {
        case .ready: return "Press \(step.keys.shortcut?.label ?? "your shortcut")"
        case .open:
            guard let action = step.action, let arrow = step.arrow else { return "Choose an action" }
            return shorten ? "Press \(arrow) to shorten it" : "Press \(arrow) for \(action.name)"
        case let .working(name): return asked(name) ? "Shortening" : "\(name)…"
        case let .done(name, seconds):
            let done = asked(name) ? "Shortened" : "\(name) done"
            return seconds.map { "\(done) in \(TestEditorModel.seconds($0))" } ?? done
        case .restored: return "Original restored"
        case let .failed(message): return message
        }
    }

    /// The shortcut's keys until the wheel is open, then the arrow; once it has run, where the actions live.
    @ViewBuilder private var keys: some View {
        if step.isDone {
            Text(step.count == 4 ? "Change the four actions, or write your own, in Settings → Actions"
                : "Change your actions, or write your own, in Settings → Actions")
                .font(.system(size: 13, weight: .medium)).lineLimit(1).opacity(0.85).foregroundStyle(.white)
                .transition(.opacity)
        } else if step.phase == .open || working {
            HStack(spacing: 14) {
                // Played, the wheel is drawn here; live, the real one is open at the caret.
                if !step.isLive { MiniWheel(model: step.wheel, ink: .white).shadow(color: .black.opacity(0.35), radius: 3) }
                if let arrow = step.arrow, step.phase == .open {
                    TryItKeys(caps: [ShortcutStep.Cap(id: 4, label: arrow, lit: 0)], spoken: arrow, pulsing: true)
                }
            }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .transition(.opacity)
        } else {
            TryItKeys(caps: step.keys.keys, spoken: step.keys.spoken, pulsing: step.phase == .ready)
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
                .transition(.opacity)
        }
    }
}

/// The wheel beat's composer: live, the real text view the action rewrites; played, the reply as text, lit once
/// it is shortened.
struct ActionsTryComposer: View {
    let step: ActionsTryStep

    var body: some View {
        if step.isLive, DebugFlags.setupSnapshots == nil {
            TryItEditor(model: step.fixture).frame(height: 78)
        } else {
            Text(text).font(.system(size: 14)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .accessibilityLabel("Reply to Léa")
        }
    }

    private var text: AttributedString {
        var text = AttributedString(step.text)
        if step.flashed { text.backgroundColor = Color.accentColor.opacity(0.28) }
        return text
    }
}
