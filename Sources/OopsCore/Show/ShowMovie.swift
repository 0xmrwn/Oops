import Foundation

/// How a walkthrough's movie is encoded: small enough to keep and to upload, sharp enough to read text in. What needs the
/// display's every pixel is cut from its frames, not from the movie.
public struct ShowMovie: Equatable, Sendable {
    /// Enough to follow a pointer and a 3D view turning, for a few megabytes a minute.
    public static let framesPerSecond = 24
    /// Hex's size for a whole display (`recording_long_edge` in `crates/capture/src/capture/macos_recording.rs` at
    /// c9dc162); H.264 stops at 4,096.
    static let longEdge = 2_560
    /// The voice, as the speech model hears it.
    public static let audioBitsPerSecond = 48_000

    public let width: Int
    public let height: Int

    public init(display: ShowDisplay) {
        let scale = min(1, Double(Self.longEdge) / Double(max(display.pixelWidth, display.pixelHeight)))
        // The encoder counts chroma in pairs of pixels.
        func even(_ pixels: Int) -> Int { max(2, Int((Double(pixels) * scale / 2).rounded()) * 2) }
        width = even(display.pixelWidth); height = even(display.pixelHeight)
    }

    /// The most the picture may take, whatever moves in it. Hex measured this ceiling on scrolling text
    /// (`peak_bit_rate` in `crates/capture-core/src/av_writer.rs` at c9dc162): 16 Mbit/s at 2560 × 1440.
    public var peakBitsPerSecond: Int {
        Int((8_330_000 * (Double(width) * Double(height) / 1_000_000).squareRoot()).rounded())
    }
}

/// Where each block of the voice goes in the movie: end to end from the walkthrough's start, so the picture and the voice
/// can't drift apart. Lost audio leaves silence its own length, and what was heard before the start is left out.
public struct ShowVoiceTrack: Equatable, Sendable {
    /// How far a block may be from the end of the last and still follow it: more than block times jitter, less than an
    /// ear notices against a picture.
    static let jitter = samplesFor(.milliseconds(20), sampleRate: DictationCapture.sampleRate)

    private let clock: ShowClock
    /// How many samples have been placed, from the start.
    public private(set) var written = 0

    public init(clock: ShowClock) { self.clock = clock }

    /// The samples to write next for a 16 kHz block whose last sample was captured at `capturedThrough`.
    public mutating func place(_ block: [Float], capturedThrough: CaptureInstant) -> [Float] {
        guard let sinceStart = capturedThrough.checkedDuration(since: clock.origin) else { return [] }
        let end = samplesFor(sinceStart, sampleRate: DictationCapture.sampleRate)
        // The start is exact: whatever a block's time jitters by, nothing from before it stays.
        let block = written == 0 ? Array(block.suffix(end)) : block
        let offset = end - block.count - written
        let placed: [Float] = if offset > Self.jitter {
            Array(repeating: 0, count: offset) + block
        } else if offset < -Self.jitter {
            Array(block.dropFirst(-offset))
        } else {
            block
        }
        written += placed.count
        return placed
    }
}
