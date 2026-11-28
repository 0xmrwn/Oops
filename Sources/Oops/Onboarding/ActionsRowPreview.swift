import OopsCore
import SwiftUI

/// Actions at work, for its row on the choice step: the wheel in miniature opens, one petal lights, it closes, and the
/// draft gives way to what that starter wrote, lit as a result is. Shorten, Translate and Tone in turn, on one draft;
/// the answers are written by hand.
@MainActor @Observable final class ActionsPreviewModel {
    static let draft = "We still expect to deliver on Thursday as planned"
    /// Each starter's place on the wheel, and what it wrote.
    static let samples: [(place: ActionPlace, result: String)] = [
        (.down, "Still on track for Thursday"), (.right, "Nous prévoyons toujours de livrer jeudi"),
        (.left, "We remain on schedule to deliver on Thursday"),
    ]
    private(set) var open = false
    private(set) var lit: ActionPlace?
    private(set) var text = ""
    private(set) var flash = 0.0

    init() { rest() }

    /// Still: a result, as the other rows rest on theirs.
    func rest() {
        open = false; lit = nil; text = Self.samples[0].result; flash = 0
    }

    func play() async {
        var index = 0
        while !Task.isCancelled {
            let (place, result) = Self.samples[index]
            withAnimation(.easeInOut(duration: 0.3)) { text = Self.draft }
            guard await wait(1.1) else { return }
            open = true
            guard await wait(0.65) else { return }
            lit = place
            guard await wait(0.55) else { return }
            open = false; lit = nil
            withAnimation(.easeInOut(duration: 0.12)) { text = result }
            withAnimation(.easeOut(duration: 0.12)) { flash = 1 }
            withAnimation(.easeIn(duration: ResultTiming.flash * 0.6).delay(ResultTiming.flash * 0.4)) { flash = 0 }
            guard await wait(2.1) else { return }
            index = (index + 1) % Self.samples.count
        }
    }

    /// The wheel alone, opening and closing, for as long as it is shown: the new-feature card's.
    func turn() async {
        defer { rest() }
        while !Task.isCancelled {
            open = true
            guard await wait(1.5) else { return }
            open = false
            guard await wait(0.9) else { return }
        }
    }

    /// The wheel held as Try it's played beat has it.
    func pose(open: Bool, lit: ActionPlace? = nil) {
        self.open = open; self.lit = lit
    }

    private func wait(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }
}

/// Actions at work, in the row's own ink: the wheel picks, then what it wrote.
struct ActionsRowPreview: View {
    let previews: FeaturePreviews

    var body: some View {
        let model = previews.actions
        HStack(spacing: 12) {
            MiniWheel(model: model, ink: .white)
            Text(verbatim: model.text).font(.system(size: 15, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.3 * model.flash)))
                .contentTransition(.opacity)
        }
        .shadow(color: .black.opacity(0.35), radius: 3)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The wheel in miniature, drawn in `ink`: its centre, and the four petals that bud out on the arrows as it opens,
/// the chosen one brighter.
struct MiniWheel: View {
    let model: ActionsPreviewModel
    let ink: Color
    private static let petals: [(place: ActionPlace, offset: CGSize)] = [
        (.up, CGSize(width: 0, height: -14)), (.right, CGSize(width: 14, height: 0)),
        (.down, CGSize(width: 0, height: 14)), (.left, CGSize(width: -14, height: 0)),
    ]

    var body: some View {
        ZStack {
            ForEach(Array(Self.petals.enumerated()), id: \.offset) { index, petal in
                let lit = model.lit == petal.place
                Circle().fill(ink.opacity(lit ? 1 : 0.45))
                    .frame(width: 12, height: 12)
                    .scaleEffect(model.open ? lit ? 1.2 : 1 : 0.4)
                    .opacity(model.open ? 1 : 0)
                    .offset(model.open ? petal.offset : .zero)
                    // Around the wheel, one after another, as the real one buds.
                    .animation(.spring(duration: 0.3, bounce: 0.4).delay(model.open ? Double(index) * 0.03 : 0), value: model.open)
                    .animation(.spring(duration: 0.2), value: lit)
            }
            Circle().fill(ink.opacity(0.9)).frame(width: 12, height: 12)
        }
        .frame(width: 40, height: 40)
    }
}
