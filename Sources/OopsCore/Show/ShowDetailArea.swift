/// The part of the display cut out around a mark, pixel for pixel: wide enough to tell what is around the target, small
/// enough that whoever looks at it isn't shown a reduced copy.
public struct ShowDetailArea: Equatable, Sendable {
    static let size = (width: 1_200, height: 900)

    /// In the display's pixels, from its top-left corner.
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int
    private let display: ShowDisplay

    /// Centred on `point`, and moved in where the display ends.
    public init(around point: ShowPoint, on display: ShowDisplay) {
        let centre = point.pixel(width: display.pixelWidth, height: display.pixelHeight)
        width = min(Self.size.width, display.pixelWidth); height = min(Self.size.height, display.pixelHeight)
        x = min(max(centre.x - width / 2, 0), display.pixelWidth - width)
        y = min(max(centre.y - height / 2, 0), display.pixelHeight - height)
        self.display = display
    }

    /// As fractions of the display.
    public var area: ShowRect {
        let w = Double(display.pixelWidth), h = Double(display.pixelHeight)
        return ShowRect(x: Double(x) / w, y: Double(y) / h, width: Double(width) / w, height: Double(height) / h)
    }
}
