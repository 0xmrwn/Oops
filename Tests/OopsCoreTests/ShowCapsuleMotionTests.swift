import CoreGraphics
@testable import OopsCore
import Testing

struct ShowCapsuleMotionTests {
    private let capsule = CGRect(x: 100, y: 100, width: 200, height: 46)

    @Test func `distance is measured from the capsule's edge`() {
        #expect(ShowCapsuleMotion.distance(from: CGPoint(x: 150, y: 120), to: capsule) == 0)
        #expect(ShowCapsuleMotion.distance(from: CGPoint(x: 340, y: 120), to: capsule) == 40)
        #expect(ShowCapsuleMotion.distance(from: CGPoint(x: 70, y: 60), to: capsule) == 50)
    }

    @Test func `the capsule clears as the pointer comes near and is gone on contact`() {
        #expect(ShowCapsuleMotion.opacity(distance: 400) == 1)
        #expect(ShowCapsuleMotion.opacity(distance: 90) == 1)
        #expect(ShowCapsuleMotion.opacity(distance: 48) == 0.5)
        #expect(ShowCapsuleMotion.opacity(distance: 6) == 0)
        #expect(ShowCapsuleMotion.opacity(distance: 0) == 0)
        let steps = stride(from: 0.0, through: 100, by: 5).map(ShowCapsuleMotion.opacity)
        #expect(steps == steps.sorted())
    }

    @Test func `the fade settles exactly, so a still pointer redraws nothing`() {
        var opacity = 1.0
        for _ in 0..<60 { opacity = ShowCapsuleMotion.faded(opacity, toward: 0, dt: 1 / 60) }
        #expect(opacity == 0)
        for _ in 0..<120 { opacity = ShowCapsuleMotion.faded(opacity, toward: 1, dt: 1 / 60) }
        #expect(opacity == 1)
    }

    @Test func `the eyes look toward the pointer and never past their sockets`() {
        #expect(ShowCapsuleMotion.look(toward: .zero) == .zero)
        let near = ShowCapsuleMotion.look(toward: CGSize(width: 40, height: 0)), far = ShowCapsuleMotion.look(toward: CGSize(width: 4000, height: 0))
        #expect(near.width > 0 && near.width < far.width && far.width < 1)
        let up = ShowCapsuleMotion.look(toward: CGSize(width: -300, height: -300))
        #expect(up.width < 0 && up.height < 0)
        #expect(hypot(up.width, up.height) < 1)
    }
}
