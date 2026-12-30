import Foundation
@testable import OopsCore
import Testing

struct ShowMovieTests {
    private func movie(_ width: Int, _ height: Int) -> ShowMovie {
        ShowMovie(display: ShowDisplay(bounds: ShowRect(x: 0, y: 0, width: 100, height: 100), pixelWidth: width, pixelHeight: height))
    }

    @Test func `a big display is scaled down in proportion and a small one is left alone`() {
        #expect((movie(3840, 2160).width, movie(3840, 2160).height) == (2560, 1440))
        #expect((movie(3024, 1964).width, movie(3024, 1964).height) == (2560, 1662))
        #expect((movie(1440, 2560).width, movie(1440, 2560).height) == (1440, 2560), "on its side")
        #expect((movie(1920, 1080).width, movie(1920, 1080).height) == (1920, 1080))
        #expect(movie(1367, 769).width.isMultiple(of: 2) && movie(1367, 769).height.isMultiple(of: 2))
        #expect(movie(1920, 1080).peakBitsPerSecond < movie(3840, 2160).peakBitsPerSecond)
    }

    private let origin = CaptureInstant(nanoseconds: 50_000_000_000)
    private func at(_ milliseconds: Int) -> CaptureInstant { origin + .milliseconds(milliseconds) }
    private func block(_ milliseconds: Int, _ value: Float = 1) -> [Float] { Array(repeating: value, count: milliseconds * 16) }

    @Test func `blocks that follow each other stay end to end whatever their times jitter by`() {
        var track = ShowVoiceTrack(clock: ShowClock(origin: origin))
        for (index, late) in [0, 8, -6, 3, 12].enumerated() {
            #expect(track.place(block(100), capturedThrough: at((index + 1) * 100 + late)).count == 1_600)
        }
        #expect(track.written == 8_000)
    }

    @Test func `nothing heard before the start gets in`() {
        var track = ShowVoiceTrack(clock: ShowClock(origin: origin))
        #expect(track.place(block(100), capturedThrough: CaptureInstant(nanoseconds: origin.nanoseconds - 1)).isEmpty)
        let across = block(60, 0.2) + block(40, 0.9)
        #expect(track.place(across, capturedThrough: at(40)) == block(40, 0.9))
        #expect(track.written == 640)

        var barely = ShowVoiceTrack(clock: ShowClock(origin: origin))
        #expect(barely.place(block(8, 0.2) + block(2, 0.9), capturedThrough: at(2)) == block(2, 0.9), "less than times jitter by")
    }

    @Test func `a late or lost microphone leaves silence its own length`() {
        var track = ShowVoiceTrack(clock: ShowClock(origin: origin))
        #expect(track.place(block(100), capturedThrough: at(400)) == block(300, 0) + block(100))
        #expect(track.place(block(100), capturedThrough: at(1_500)) == block(1_000, 0) + block(100))
        #expect(track.written == 1_500 * 16)
    }

    @Test func `audio told twice is written once`() {
        var track = ShowVoiceTrack(clock: ShowClock(origin: origin))
        _ = track.place(block(200), capturedThrough: at(200))
        #expect(track.place(block(100, 0.5), capturedThrough: at(250)).count == 800)
        #expect(track.written == 4_000)
    }
}
