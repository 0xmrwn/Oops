import CoreGraphics

/// How the overview lays out a walkthrough's pictures: in order, left to right then down, as large as they can be in an
/// image that a model still reads at its full size.
public struct ShowSheet: Equatable, Sendable {
    /// The most pictures on it: with more, none could be made out.
    public static let limit = 30
    static let side = 2_000.0, margin = 24.0, largest = 1_200.0
    /// Above each picture, for its number and time.
    public static let label = 44.0

    public let columns: Int
    public let picture: CGSize
    public let size: CGSize

    /// For `count` pictures `aspect` times as wide as they are high.
    public init?(count: Int, aspect: Double) {
        let count = min(count, Self.limit)
        guard count >= 1, aspect > 0, aspect.isFinite else { return nil }
        func rows(_ columns: Int) -> Int { (count + columns - 1) / columns }
        func width(_ columns: Int) -> Double {
            let across = (Self.side - Self.margin) / Double(columns) - Self.margin
            let down = (Self.side - Self.margin) / Double(rows(columns)) - Self.margin - Self.label
            return min(across, down * aspect, Self.largest)
        }
        var columns = 1
        for more in 1...count where width(more) > width(columns) { columns = more }
        self.columns = columns
        picture = CGSize(width: width(columns).rounded(.down), height: (width(columns) / aspect).rounded(.down))
        size = CGSize(width: Self.margin + Double(columns) * (picture.width + Self.margin),
                      height: Self.margin + Double(rows(columns)) * (picture.height + Self.label + Self.margin))
    }

    /// Where the picture at `index` goes, from the top-left corner. Its label is just above.
    public func place(_ index: Int) -> CGRect {
        let column = Double(index % columns), row = Double(index / columns)
        return CGRect(x: Self.margin + column * (picture.width + Self.margin),
                      y: Self.margin + Self.label + row * (picture.height + Self.label + Self.margin), width: picture.width, height: picture.height)
    }
}
