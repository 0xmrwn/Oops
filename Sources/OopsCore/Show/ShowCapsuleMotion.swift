import Foundation

/// How Show's capsule answers the pointer: its eyes follow it, and the whole capsule clears as it comes near, so what is
/// under it can be pointed at.
public enum ShowCapsuleMotion {
    /// Within `gone` points of the capsule nothing of it shows; `fade` points further out it is whole.
    static let gone = 6.0, fade = 84.0
    /// How far off the pointer has the eyes most of the way over.
    static let reach = 160.0
    /// Time constants, in seconds: it clears faster than it comes back.
    static let clearing = 0.05, returning = 0.14, looking = 0.07

    /// How far `point` is from `rect`, 0 inside it.
    public static func distance(from point: CGPoint, to rect: CGRect) -> Double {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX), dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return hypot(dx, dy)
    }

    /// The capsule's opacity with the pointer `distance` points from its edge.
    public static func opacity(distance: Double) -> Double {
        let x = min(max((distance - gone) / fade, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Where the eyes look, -1 to 1 each way, for a pointer `offset` from them: its direction, and further over the
    /// further it is.
    public static func look(toward offset: CGSize) -> CGSize {
        let distance = hypot(offset.width, offset.height)
        guard distance > 0 else { return .zero }
        let scale = 1 / (distance + reach)
        return CGSize(width: offset.width * scale, height: offset.height * scale)
    }

    /// One step of the fade, `dt` seconds after the last.
    public static func faded(_ current: Double, toward target: Double, dt: Double) -> Double {
        eased(current, toward: target, dt: dt, tau: target < current ? clearing : returning)
    }

    /// One step of the eyes' move.
    public static func looked(_ current: CGSize, toward target: CGSize, dt: Double) -> CGSize {
        CGSize(width: eased(current.width, toward: target.width, dt: dt, tau: looking),
               height: eased(current.height, toward: target.height, dt: dt, tau: looking))
    }

    /// Along an exponential, landing on `target` once the rest can't be seen, so a still pointer redraws nothing.
    private static func eased(_ current: Double, toward target: Double, dt: Double, tau: Double) -> Double {
        let next = current + (target - current) * (1 - exp(-max(dt, 0) / tau))
        return abs(target - next) < 0.004 ? target : next
    }
}
