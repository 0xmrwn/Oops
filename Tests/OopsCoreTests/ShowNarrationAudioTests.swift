@testable import OopsCore
import XCTest

/// Where recorded samples fall on the walkthrough's clock. The gap cases follow Hex's timeline tests
/// (`src/capture_host/timeline.rs` at c9dc162).
final class ShowNarrationAudioTests: XCTestCase {
    private let clock = ShowClock(origin: .show(0))

    func testAMicrophoneThatStartsLateMovesEveryTime() {
        var audio = ShowNarrationAudio()
        XCTAssertNil(audio.instant(atMs: 0))
        audio.append(voice(100), capturedThrough: .show(350))
        audio.append(voice(100), capturedThrough: .show(450))
        XCTAssertEqual(audio.samples.count, 200 * 16)
        XCTAssertEqual(audio.instant(atMs: 0), .show(250))
        XCTAssertEqual(audio.instant(atMs: 180), .show(430))
        // Starting late isn't losing audio between two blocks.
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 1_000), [])
    }

    func testLostAudioIsSilenceWhereItHappened() {
        var audio = ShowNarrationAudio()
        audio.append(voice(100), capturedThrough: .show(100))
        audio.append(voice(100), capturedThrough: .show(500))
        XCTAssertEqual(audio.samples, voice(100) + [Float](repeating: 0, count: 300 * 16) + voice(100))
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 1_000), [ShowGap(source: .microphone, startMs: 100, endMs: 400)])
        for milliseconds in [0, 99, 100, 249, 250, 399, 400, 499] {
            XCTAssertEqual(audio.instant(atMs: milliseconds), .show(milliseconds))
        }
    }

    func testALongLossIsShortenedAndBothSidesKeepTheirTimes() {
        var audio = ShowNarrationAudio()
        audio.append(voice(100), capturedThrough: .show(100))
        // An hour later, or a wrong time: neither fills the memory with silence.
        audio.append(voice(100), capturedThrough: .show(3_600_000))
        XCTAssertEqual(audio.samples.count, (100 + 10_000 + 100) * 16)
        XCTAssertEqual(audio.instant(atMs: 50), .show(50))
        // A word that runs into the silence, and one the correction starts a little early.
        XCTAssertEqual(audio.instant(atMs: 600), .show(600))
        XCTAssertEqual(audio.instant(atMs: 9_900), .show(3_599_700))
        XCTAssertEqual(audio.instant(atMs: 10_150), .show(3_599_950))
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 3_600_000), [ShowGap(source: .microphone, startMs: 100, endMs: 3_599_900)])
    }

    func testAGapIsKeptToTheWalkthrough() {
        var audio = ShowNarrationAudio()
        audio.append(voice(100), capturedThrough: .show(-900))
        audio.append(voice(100), capturedThrough: .show(-500))
        audio.append(voice(100), capturedThrough: .show(300))
        audio.append(voice(100), capturedThrough: .show(900))
        audio.append(voice(100), capturedThrough: .show(1_500))
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 700), [ShowGap(source: .microphone, startMs: 0, endMs: 200),
                                                                    ShowGap(source: .microphone, startMs: 300, endMs: 700)])
    }

    func testAMicrophoneMeantToBeOnThroughoutHasGapsAtEitherEnd() {
        var audio = ShowNarrationAudio()
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 700, isWhole: true), [ShowGap(source: .microphone, startMs: 0, endMs: 700)])
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 0, isWhole: true), [])
        audio.append(voice(100), capturedThrough: .show(600))
        audio.append(voice(100), capturedThrough: .show(700))
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 950, isWhole: true), [ShowGap(source: .microphone, startMs: 0, endMs: 500)])
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 2_000, isWhole: true), [ShowGap(source: .microphone, startMs: 0, endMs: 500),
                                                                                     ShowGap(source: .microphone, startMs: 700, endMs: 2_000)])
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 2_000), [])
    }

    func testAClockThatDriftsIsFollowedWithoutTouchingTheAudio() {
        var audio = ShowNarrationAudio()
        // A microphone 1% slow: 100 ms of samples take 101 ms, for 20 s.
        for block in 1 ... 200 { audio.append(voice(100), capturedThrough: .show(block * 101)) }
        XCTAssertEqual(audio.samples.count, 20_000 * 16)
        XCTAssertEqual(audio.gaps(clock: clock, durationMs: 30_000), [])
        for milliseconds in stride(from: 0, to: 20_000, by: 500) {
            let error = clock.milliseconds(at: audio.instant(atMs: milliseconds) ?? .zero).map { abs($0 - milliseconds * 101 / 100) }
            XCTAssertLessThanOrEqual(error ?? .max, 22, "at \(milliseconds) ms")
        }
    }

    func testJitterIsNotFollowed() {
        var audio = ShowNarrationAudio()
        audio.append(voice(100), capturedThrough: .show(100))
        audio.append(voice(100), capturedThrough: .show(212))
        audio.append(voice(100), capturedThrough: .show(291))
        XCTAssertEqual(audio.samples.count, 300 * 16)
        XCTAssertEqual(audio.instant(atMs: 250), .show(250))
        audio.append([], capturedThrough: .show(5_000))
        XCTAssertEqual(audio.samples.count, 300 * 16)
    }

    private func voice(_ milliseconds: Int) -> [Float] { [Float](repeating: 0.5, count: milliseconds * 16) }
}

extension CaptureInstant {
    /// `ms` after a walkthrough that starts at an ordinary uptime; before it when negative.
    static func show(_ milliseconds: Int) -> CaptureInstant {
        CaptureInstant(nanoseconds: UInt64(912_345_000_000_000 + milliseconds * 1_000_000))
    }
}
