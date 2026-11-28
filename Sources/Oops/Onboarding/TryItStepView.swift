import OopsCore
import SwiftUI

/// The Try it step over Hello's wallpaper: Hello's team chat again, now with the person's own message
/// waiting in its composer, and their shortcut's keys beneath it. Pressing them corrects the reply in
/// place; the title then says what really happened, and one line beneath says how to undo it.
struct TryItStepView: View {
    let step: TryItStep
    let next: () -> Void

    var body: some View {
        OnboardingStepLayout(height: 430) { column } primary: {
            if step.isDone { OnboardingNextButton(title: "Continue", action: next).transition(.scale(scale: 0.9).combined(with: .opacity)) }
        } skip: {
            if !step.isDone, step.phase != .working { OnboardingSkipButton(action: next).transition(.opacity) }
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
            TryItTeamChat(messages: [(HelloDraft.opener, false)]) { TryItFixComposer(step: step) }.padding(.top, 24)
            keys.padding(.top, 26)
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: step.phase)
        .animation(.spring(duration: 0.35), value: step.recording)
    }

    private var failed: Bool {
        if step.recording { return step.shortcuts.error != nil }
        if case .failed = step.phase { return true } else { return false }
    }

    /// The shortcut as it is saved right now, so a Change here retitles it at once; a chord the
    /// recorder refuses says why here, where the Shortcut step says it under its keys.
    private var title: String {
        if step.recording { return step.shortcuts.error ?? "Press the new shortcut" }
        switch step.phase {
        case .ready, .working: return "Press \(step.shortcuts.shortcut?.label ?? "your shortcut")"
        case let .fixed(changes, seconds):
            let fixes = TestEditorModel.fixesLabel(changes)
            return seconds.map { "\(fixes) in \(TestEditorModel.seconds($0))" } ?? fixes
        case .restored: return "Original restored"
        case .clear: return "Already clear"
        case .failed(let message): return message
        }
    }

    /// After a fix, the one hint D10 asks for: the same shortcut takes it back, and then puts it back.
    private var hint: String? {
        let label = step.shortcuts.shortcut?.label ?? "your shortcut"
        switch step.phase {
        case .fixed: return "Press \(label) again to undo"
        case .restored: return "Press \(label) to fix it again"
        default: return nil
        }
    }

    /// The keys to press until it's done; Continue then takes over in the footer, and the hint sits
    /// where the keys were.
    @ViewBuilder private var keys: some View {
        if let hint {
            Text(hint).font(.system(size: 13, weight: .medium)).lineLimit(1).opacity(0.85).foregroundStyle(.white)
                .contentTransition(.opacity).transition(.opacity)
        } else if !step.isDone {
            let caps = step.shortcuts.keys
            let side = TryItKeys.side(caps)
            // One row at the keys' height; the hairline keeps Change shortcut from reading as a key to press.
            HStack(spacing: 12) {
                TryItKeys(caps: caps, spoken: step.recording ? "Recording" : step.shortcuts.spoken, pulsing: step.phase == .ready && !step.recording)
                Capsule().fill(.white.opacity(0.3)).frame(width: 1, height: side * 0.6).accessibilityHidden(true)
                ShortcutChangeKey(recording: step.recording, height: side, radius: 10, font: 13) {
                    if step.recording { step.cancelChange() } else { step.change() }
                }
                .disabled(step.phase == .working)
            }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .transition(.opacity)
        }
    }
}

/// The shortcut's keys, small, breathing while they wait and lit and sunk the moment each goes down;
/// while recording, the modifiers held so far.
struct TryItKeys: View {
    let caps: [ShortcutStep.Cap]
    let spoken: String
    let pulsing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beat = false

    /// The keys' height: Hyper's legend takes two lines, and the other keys grow with it.
    static func side(_ caps: [ShortcutStep.Cap]) -> CGFloat { caps.contains { !$0.parts.isEmpty } ? 46 : 38 }

    var body: some View {
        // A held key stops the breathing: the keys answer the hand instead.
        let canBreathe = pulsing && caps.allSatisfy { $0.lit == 0 && $0.parts.allSatisfy { $0.lit == 0 } }
        let breathing = !reduceMotion && beat && canBreathe
        let side = Self.side(caps)
        HStack(spacing: 6) {
            if caps.isEmpty {
                RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.25, dash: [5, 4]))
                    .frame(width: 38, height: 38)
            }
            ForEach(caps) { cap in
                let wide = cap.label.count > 1
                Group {
                    if cap.parts.isEmpty {
                        Text(cap.label).font(.system(size: wide ? 13 : 17, weight: .medium, design: .rounded))
                    } else {
                        // The Shortcut step's proportions (a smaller modifier row), and a point lower:
                        // the bright name outweighs the faint row, so the block's middle reads high.
                        HyperLegend(cap: cap, size: 13, partSize: 8).offset(y: 1)
                    }
                }
                .padding(.horizontal, wide ? 10 : 0).frame(minWidth: side, minHeight: side)
                .background {
                    Color.clear.glassEffect(.clear.tint(.white.opacity(max(0.4 * cap.lit, breathing ? 0.22 : 0.06))), in: .rect(cornerRadius: 10))
                }
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(max(0.25 + 0.6 * cap.lit, breathing ? 0.55 : 0.25)), lineWidth: 1) }
                .shadow(color: .white.opacity(0.35 * cap.lit), radius: 10)
                .scaleEffect(cap.down ? 0.92 : 1)
                .offset(y: cap.down ? 2 : 0)
                .animation(.spring(duration: 0.18, bounce: 0.35), value: cap.down)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .scaleEffect(breathing ? 1.04 : 1)
        .animation(.spring(duration: 0.25), value: caps.map(\.label))
        .repeatingMotion($beat, animation: .easeInOut(duration: 0.9).repeatForever(), enabled: canBreathe)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

/// Fix's composer: live, the real text view the pipeline corrects; replaying (and offscreen), the reply as text, its
/// fixed words flashed as the drop flashes them in other apps.
struct TryItFixComposer: View {
    let step: TryItStep

    var body: some View {
        if step.isLive, DebugFlags.setupSnapshots == nil {
            TryItEditor(model: step.fixture, label: "Message").frame(height: 78)
        } else {
            Text(flashed).font(.system(size: 14)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .accessibilityLabel("Message")
        }
    }

    private var flashed: AttributedString {
        let text = step.replayText as NSString
        var result = AttributedString(), cursor = 0
        for range in step.replayFlash.sorted(by: { $0.location < $1.location }) where range.location >= cursor && NSMaxRange(range) <= text.length {
            result += AttributedString(text.substring(with: NSRange(location: cursor, length: range.location - cursor)))
            var word = AttributedString(text.substring(with: range))
            word.backgroundColor = Color.accentColor.opacity(0.28)
            result += word
            cursor = NSMaxRange(range)
        }
        result += AttributedString(text.substring(from: cursor))
        return result
    }
}

/// Settings' Try editor (a real NSTextView), dressed as the window's composer: the pipeline captures and
/// replaces it through Accessibility exactly as it does another app's, and flashes the fixed words.
struct TryItEditor: NSViewRepresentable {
    let model: TestEditorModel
    let label: String

    func makeCoordinator() -> DraftEditor.Coordinator { DraftEditor.Coordinator(model: model) }

    func makeNSView(context: Context) -> DraftEditorView {
        let view = DraftEditorView(initialText: model.keptDraft ?? "")
        view.appearance = NSAppearance(named: .aqua)
        let font = NSFont.systemFont(ofSize: 14)
        view.textView.textContainerInset = NSSize(width: 8, height: 8)
        view.textView.font = font
        view.textView.typingAttributes[.font] = font
        view.textView.textStorage?.addAttribute(.font, value: font, range: NSRange(location: 0, length: (view.text as NSString).length))
        view.textView.setAccessibilityLabel(label)
        view.textView.delegate = context.coordinator
        model.editor = view
        return view
    }

    func updateNSView(_ view: DraftEditorView, context: Context) {}
}
