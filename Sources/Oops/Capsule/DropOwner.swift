import AppKit
import SwiftUI

/// A feature that shows itself in the drop.
struct DropFeature: Hashable, Sendable {
    let name: String
    static let fix = DropFeature(name: "fix")
    static let dictate = DropFeature(name: "dictate")
    static let actions = DropFeature(name: "actions")
    /// A walkthrough being recorded.
    static let show = DropFeature(name: "show")
    /// An agent run: at the caret while the person stays in its field, and nowhere while they work elsewhere.
    static let agent = DropFeature(name: "agent")
}

/// The drop and the flash over the draft, which one feature holds at a time. A feature claims them
/// with the view it shows in the drop, and holds them while it is at work or its drop is up, unless that drop only
/// offers something with nothing under way; a claim by another feature meanwhile is refused, and nothing of the
/// holder's changes.
@MainActor final class DropOwner {
    let panel = CapsulePanel()
    let highlight = HighlightOverlay()
    private var claimed: (feature: DropFeature, busy: () -> Bool, passive: () -> Bool, released: () -> Void)?
    /// Whose view the panel holds: kept between claims, so a feature claiming again finds its view as it left it.
    private(set) var shown: DropFeature?
    /// Runs once a drop has gone, on the next turn of the run loop so its feature has let go: a feature waiting for
    /// the drop (an agent run's status) can take it then.
    var onIdle: (() -> Void)?

    init() {
        // The flash never outlives the drop it belongs to.
        panel.onHide = { [weak self] in
            self?.highlight.clear()
            self?.claimed?.released()
            DispatchQueue.main.async { self?.onIdle?() }
        }
    }

    /// The feature that last claimed the drop and hasn't let go of it, at work or not.
    var claimant: DropFeature? { claimed?.feature }

    /// The feature holding the drop: the last to claim it, while it is at work or its drop is up and not passive.
    var holder: DropFeature? {
        guard let claimed, claimed.busy() || panel.isShown && !claimed.passive() else { return nil }
        return claimed.feature
    }

    /// Gives the drop to `feature`, with `content` in the panel unless its view is already there, in a panel of
    /// `size`, its drop `centred` across it or hugging the placement's corner. False while another feature holds
    /// it: the caller shows nothing. `busy` says whether the feature is still at work, which holds the drop while
    /// it has yet to show; `passive`, whether its drop only offers something (a result's button), which another
    /// feature may take over rather than wait out. `released` runs when the drop hides, or when another feature takes
    /// it over: whatever the feature kept for as long as its drop was up goes then.
    func claim(_ feature: DropFeature, busy: @escaping () -> Bool, passive: @escaping () -> Bool = { false }, released: @escaping () -> Void = {},
               size: CGSize = CapsulePanel.standard, centred: Bool = false, content: () -> AnyView) -> Bool {
        if let holder, holder != feature { return false }
        if let claimed, claimed.feature != feature { claimed.released() }
        panel.resize(size, centred: centred)
        if shown != feature {
            highlight.clear()
            panel.setContent(content())
            shown = feature
        }
        claimed = (feature, busy, passive, released)
        // Only an agent's drop opens anything or narrates its work: no other feature's drop inherits either, nor a
        // run's timer or progress.
        panel.model.open = nil; panel.model.narrates = false; panel.model.clearRun()
        return true
    }

    /// Lets go of the drop at once if `feature` holds it, hiding its drop: an agent run the person has left keeps
    /// going without it, and Fix, Dictate or another action can claim it straight away.
    func yield(_ feature: DropFeature) {
        guard claimed?.feature == feature else { return }
        claimed = nil
        if shown == feature, panel.isShown { panel.hide() }
    }

    /// Holds the drop for `feature` while `busy`, with nothing in the shared panel: a feature drawing in its own
    /// window still waits its turn and makes the others wait theirs. A passive drop showing goes, as it would when a
    /// feature claims the panel, and what it offered ends with it.
    func hold(_ feature: DropFeature, busy: @escaping () -> Bool) -> Bool {
        guard holder == nil else { return false }
        if panel.isShown { panel.hide() }
        claimed = (feature, busy, { false }, {})
        panel.model.open = nil; panel.model.narrates = false; panel.model.clearRun()
        return true
    }
}
