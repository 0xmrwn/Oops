/// Finds the picture that was on the display at a moment. macOS sends one only when something changes, and a little late,
/// so the right one is the last from before the moment, which may still be on its way.
public struct ShowFramePick<Picture> {
    public let moment: CaptureInstant
    public private(set) var picked: (picture: Picture, at: CaptureInstant)?

    /// `newest` is the last picture that has come so far.
    public init(moment: CaptureInstant, newest: (picture: Picture, at: CaptureInstant)?) {
        self.moment = moment; picked = newest
    }

    /// Takes the next picture in, and returns whether the pick is settled: what comes after the moment shows what the
    /// mark led to, not what it was made on.
    public mutating func offer(_ picture: Picture, at instant: CaptureInstant) -> Bool {
        if instant <= moment || picked == nil { picked = (picture, instant) }
        return instant >= moment
    }
}
