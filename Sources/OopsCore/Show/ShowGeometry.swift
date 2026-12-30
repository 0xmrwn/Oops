import Foundation

/// A place on the recorded display, as fractions of its width and height from the top-left corner, so it means the same
/// on the screen, in a full-size frame and in a scaled movie.
public struct ShowPoint: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double

    /// Kept to seven decimals: under a thousandth of a pixel on an 8K display, and short in the file.
    public init(x: Double, y: Double) {
        self.x = (x * 10_000_000).rounded() / 10_000_000
        self.y = (y * 10_000_000).rounded() / 10_000_000
    }

    /// The pixel holding this point in an image of the whole display, counted from its top-left corner.
    public func pixel(width: Int, height: Int) -> (x: Int, y: Int) {
        // A pointer rests on whole points, which are the edges of pixels, and the rounding above can leave it a hair
        // before its own: a thousandth of a pixel takes that back.
        func index(_ fraction: Double, _ count: Int) -> Int { min(max(Int(fraction * Double(count) + 0.001), 0), count - 1) }
        return (index(x, width), index(y, height))
    }

    var isOnDisplay: Bool { (0...1).contains(x) && (0...1).contains(y) }
}

public struct ShowRect: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    var isUsable: Bool { [x, y, width, height].allSatisfy(\.isFinite) && width > 0 && height > 0 }

    /// Whether this is a part of the display in `ShowPoint`'s fractions, give or take a rounding error.
    var isOnDisplay: Bool { isUsable && x >= 0 && y >= 0 && x + width <= 1.000_01 && y + height <= 1.000_01 }
}

/// The recorded display, as it was when the walkthrough started.
public struct ShowDisplay: Codable, Equatable, Sendable {
    /// Its place among the displays, in Core Graphics' global points: y grows downwards from the main display's top-left
    /// corner, so a display to the left of it or above it has a negative origin.
    public let bounds: ShowRect
    /// Its size in physical pixels.
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(bounds: ShowRect, pixelWidth: Int, pixelHeight: Int) {
        self.bounds = bounds; self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight
    }

    /// Room for any display, and small enough to count pixels in without overflowing.
    var isUsable: Bool { bounds.isUsable && (1...100_000).contains(pixelWidth) && (1...100_000).contains(pixelHeight) }

    /// Where a global point (a `CGEvent` location) is on this display; nil off it. The right and bottom edges belong to
    /// the next display.
    public func point(atGlobal location: CGPoint) -> ShowPoint? {
        let x = location.x - bounds.x, y = location.y - bounds.y
        guard x >= 0, y >= 0, x < bounds.width, y < bounds.height else { return nil }
        return ShowPoint(x: x / bounds.width, y: y / bounds.height)
    }
}
