import AppKit
import OopsCore
import QuartzCore

/// Follows the pointer for Show's capsule, a sample per display frame: where its eyes look, and how much of it shows
/// (`ShowCapsuleMotion`). The whole panel fades, since glass ignores the opacity of the view it is on. A pointer that
/// rests changes nothing.
@MainActor final class ShowPointerFollower {
    private let panel: CapsulePanel
    private let pointer: () -> CGPoint
    private let looked: (CGSize) -> Void
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private var look = CGSize.zero

    /// `pointer` is in screen points.
    init(panel: CapsulePanel, pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }, looked: @escaping (CGSize) -> Void) {
        self.panel = panel; self.pointer = pointer; self.looked = looked
    }

    func start() {
        guard link == nil else { return }
        let link = panel.panel.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Leaves the panel as clear as it is.
    func stop() { link?.invalidate(); link = nil; last = nil }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = last.map { link.timestamp - $0 } ?? 0
        last = link.timestamp
        step(pointer: pointer(), dt: dt)
    }

    /// One frame, `dt` seconds after the last, with the pointer at `pointer` in screen points.
    func step(pointer: CGPoint, dt: Double) {
        let drop = panel.dropFrame
        let opacity = Double(panel.panel.alphaValue)
        let target = ShowCapsuleMotion.opacity(distance: ShowCapsuleMotion.distance(from: pointer, to: drop))
        let next = ShowCapsuleMotion.faded(opacity, toward: target, dt: dt)
        if next != opacity { panel.panel.alphaValue = next }
        // Screen points go up, the eyes' look goes down.
        let eyes = CGPoint(x: drop.minX + EyesDropView.drop / 2, y: drop.midY)
        let toward = ShowCapsuleMotion.look(toward: CGSize(width: pointer.x - eyes.x, height: eyes.y - pointer.y))
        let turned = ShowCapsuleMotion.looked(look, toward: toward, dt: dt)
        if turned != look { look = turned; looked(turned) }
    }
}
