import OopsCore
import SwiftUI

/// Show's capsule on its glass, entering and leaving with the shared panel as the other drops do. It lets clicks
/// through unless it has something to press.
struct ShowDropView: View {
    let model: ShowDropModel
    @ObservedObject var capsule: CapsuleModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layout: ShowCapsuleLayout {
        ShowCapsuleLayout(model.state, introducing: model.introducing, marks: model.marks, action: model.action != nil)
    }

    var body: some View {
        let layout = layout
        ShowCapsule(model: model, layout: layout, reduceMotion: reduceMotion)
            .glassEffect(.regular, in: .capsule)
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.12), value: layout)
            .scaleEffect(capsule.presented ? 1 : 0.35)
            .opacity(capsule.presented ? 1 : 0)
            .padding(14)
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : capsule.presented ? .spring(duration: 0.45, bounce: 0.3) : .easeIn(duration: 0.22),
                       value: capsule.presented)
            .onAppear { capsule.width = layout.width }
            .onChange(of: layout.width) { _, width in capsule.width = width }
            .allowsHitTesting(model.action != nil)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
            .accessibilityHidden(!capsule.presented)
    }

    private var label: String {
        let text = model.state.text(marks: model.marks)
        guard model.state == .recording, model.marks > 0 else { return text }
        return text + (model.marks == 1 ? ", 1 mark" : ", \(model.marks) marks")
    }
}

/// The capsule's content: the eyes, then the state's words with its button if it has one, or, while recording, the
/// voice, the time and the marks. The drop and the lab both show this view.
struct ShowCapsule: View {
    let model: ShowDropModel
    let layout: ShowCapsuleLayout
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: 0) {
            ShowEyes(model: model, reduceMotion: reduceMotion).frame(width: EyesDropView.drop, height: EyesDropView.drop)
                .frame(width: layout.meters ? ShowCapsuleLayout.eyes : EyesDropView.drop, alignment: .leading)
            if layout.meters { meters.transition(.opacity) } else if !layout.text.isEmpty {
                Text(layout.text).font(Font(DictationLivePreview.font)).lineLimit(1).fixedSize()
                    .id(layout.text).transition(.opacity)
                    .accessibilityHidden(true) // The drop's own label reads the state.
            }
            if let action = model.action {
                Color.clear.frame(width: ShowCapsuleLayout.gap)
                DropActionButton(symbol: action.symbol, label: action.label, action: action.perform).help(action.label)
            }
        }
        .foregroundStyle(.primary)
        .environment(\.voiceOnRegularGlass, true)
        .frame(width: layout.width, height: EyesDropView.drop, alignment: .leading)
        .clipShape(Capsule())
    }

    private var meters: some View {
        HStack(spacing: 0) {
            ShowVoice(loudness: model.loudness, reduceMotion: reduceMotion)
                .frame(width: ShowCapsuleLayout.voice, height: EyesDropView.drop)
            if let startedAt = model.startedAt {
                DropClock(startedAt: startedAt, scale: 1, ink: .primary, halo: .clear)
                    .frame(width: ShowCapsuleLayout.clock)
            }
            if model.marks > 0 {
                Text("\(model.marks)").font(Font(ShowCapsuleLayout.countFont))
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(model.marks)))
                    .frame(width: ShowCapsuleLayout.badge(model.marks), height: 20)
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.55), lineWidth: 1.2))
                    .padding(.leading, ShowCapsuleLayout.spacing)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Where the capsule's content sits, and so its width: computed rather than measured, so the glass and the part of the
/// screen that clears for the pointer agree.
@MainActor struct ShowCapsuleLayout: Equatable {
    static let eyes: CGFloat = 42, voice: CGFloat = 74, gap: CGFloat = 6, spacing: CGFloat = 8, trail: CGFloat = 16
    static let countFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    /// Room for ten minutes and more from the start, so the capsule never moves for a digit.
    static let clock = DropLabel.measure("00:00", DropClock.font(1))
    static func badge(_ marks: Int) -> CGFloat { max(20, DropLabel.measure("\(marks)", countFont) + 11) }

    /// The voice, the time and the marks, in place of words.
    let meters: Bool
    /// The words as shown, cut to leave room for the button.
    let text: String
    let width: CGFloat

    init(_ state: ShowDropState, introducing: Bool, marks: Int, action: Bool) {
        meters = state == .recording && !introducing
        if meters {
            text = ""
            width = Self.eyes + Self.voice + Self.clock + (marks > 0 ? Self.spacing + Self.badge(marks) : 0) + Self.trail
        } else if state == .starting {
            // The eyes alone, for the moment before anything records.
            (text, width) = ("", EyesDropView.drop)
        } else {
            let font = DictationLivePreview.font, end = action ? Self.gap + EyesDropView.drop : Self.trail
            text = DropLabel.fitted([state.text(marks: marks)], room: DropShelf.width - EyesDropView.drop - end, font: font, divider: 0).first ?? ""
            width = EyesDropView.drop + DropLabel.measure(text, font) + end
        }
    }
}

/// The eyes: on the pointer, a blink for each mark, and the check once the walkthrough is ready. With Reduce Motion they
/// keep their resting look.
private struct ShowEyes: View {
    let model: ShowDropModel
    let reduceMotion: Bool
    @State private var lid = 0.0

    var body: some View {
        let ready = model.state == .ready
        DashEyes(look: ready ? .zero : reduceMotion ? DashEyes.restingLook : model.look, lid: lid, check: ready ? 1 : 0, ink: .primary, halo: .clear)
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.32), value: ready)
            .onChange(of: model.marks) { _, marks in
                guard marks > 0, !reduceMotion else { return }
                withAnimation(.easeIn(duration: 0.07)) { lid = 1 } completion: { withAnimation(.easeOut(duration: 0.13)) { lid = 0 } }
            }
            .accessibilityHidden(true)
    }
}

/// The voice as Hex's dots: they swell with it, and lie in a faint line while nothing is heard.
private struct ShowVoice: View {
    let loudness: DictationLoudnessFeed
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if DotScopeMetalPipeline.shared != nil {
            hexVisualizer(phase: .recording, loudness: 0, live: { @MainActor in loudness.level }, isDark: scheme == .dark,
                          reduceMotion: reduceMotion, fade: 12)
        } else {
            WaveVisualizer(phase: .recording, loudness: loudness.level, isDark: scheme == .dark, reduceMotion: reduceMotion)
        }
    }
}
