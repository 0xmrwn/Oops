import Foundation
@testable import OopsCore
import Testing

/// Times, places and the order of a walkthrough, on the synthetic takes.
struct ShowTimelineTests {
    @Test func `host instants become whole milliseconds since the start`() {
        let clock = ShowClock(origin: CaptureInstant(nanoseconds: 5_000_000_000))
        #expect(clock.milliseconds(at: clock.origin) == 0)
        #expect(clock.milliseconds(at: CaptureInstant(nanoseconds: 5_000_999_999)) == 0, "rounded down")
        #expect(clock.milliseconds(at: CaptureInstant(nanoseconds: 5_001_000_000)) == 1)
        #expect(clock.milliseconds(at: CaptureInstant(nanoseconds: 4_999_999_999)) == nil, "before the start is outside")
    }

    @Test func `the same place reads the same at any scale`() throws {
        let bounds = ShowRect(x: 0, y: 0, width: 1_440, height: 900)
        let location = CGPoint(x: 1_084, y: 136)
        for (scale, pixel) in [(1, (1_084, 136)), (2, (2_168, 272)), (3, (3_252, 408))] {
            let display = ShowDisplay(bounds: bounds, pixelWidth: 1_440 * scale, pixelHeight: 900 * scale)
            let point = try #require(display.point(atGlobal: location))
            #expect(point == ShowPoint(x: 1_084.0 / 1_440, y: 136.0 / 900))
            #expect(point.pixel(width: display.pixelWidth, height: display.pixelHeight) == pixel)
        }
    }

    @Test func `every whole point keeps its own pixel`() {
        for (points, pixels) in [(1_440, 2_880), (1_920, 3_840), (3_008, 6_016), (900, 900)] {
            let display = ShowDisplay(bounds: ShowRect(x: 0, y: 0, width: Double(points), height: 100), pixelWidth: pixels, pixelHeight: 100)
            let moved = (0..<points).filter { x in
                display.point(atGlobal: CGPoint(x: x, y: 0))?.pixel(width: pixels, height: 100).x != x * pixels / points
            }
            #expect(moved.isEmpty, "\(points) points: \(moved.prefix(5))")
        }
    }

    @Test func `a place keeps its pixel in a scaled frame`() {
        let display = ShowRunsPage.display
        let moved = (0..<1_440).filter { x in
            display.point(atGlobal: CGPoint(x: x, y: 0))?.pixel(width: 1_000, height: 625).x != x * 1_000 / 1_440
        }
        #expect(moved.isEmpty, "\(moved.prefix(5))")
    }

    @Test func `a display left of and above the main one keeps its own corner`() throws {
        let take = ShowFixtures.scene(), display = take.display
        #expect(display.point(atGlobal: CGPoint(x: -1_920, y: -1_080)) == ShowPoint(x: 0, y: 0))
        #expect(display.point(atGlobal: CGPoint(x: -960, y: -540)) == ShowPoint(x: 0.5, y: 0.5))
        // The cable, to the pixel.
        let cable = try #require(display.point(atGlobal: ShowFixtures.cable))
        #expect(cable.pixel(width: display.pixelWidth, height: display.pixelHeight) == (1_281, 1_319))
        // Its far edges are the next display's first points.
        #expect(display.point(atGlobal: CGPoint(x: 0, y: -540)) == nil)
        #expect(display.point(atGlobal: CGPoint(x: -960, y: 0)) == nil)
        #expect(display.point(atGlobal: CGPoint(x: -1_920.5, y: -540)) == nil)
        let corner = try #require(display.point(atGlobal: CGPoint(x: -0.001, y: -0.001)))
        #expect(corner.pixel(width: display.pixelWidth, height: display.pixelHeight) == (3_839, 2_159))
    }

    @Test func `a pointer that leaves the display is kept without a place`() {
        let samples = ShowFixtures.scene().session().pointer
        #expect(samples.map { $0.position == nil } == [false, false, false, true, false])
        #expect(samples.map(\.atMs) == [4_000, 5_000, 6_000, 7_000, 8_000])
    }

    @Test func `marks stay distinct on identical pixels, with or without word timing`() {
        #expect(ShowRunsPage.tableTop(atMs: 4_200) == ShowRunsPage.tableTop(atMs: 5_600), "nothing moved between the two pins")
        for transcript in [nil, ShowTranscript(untimed: ShowFixtures.narration)] {
            let session = ShowFixtures.runs(transcript: transcript).session()
            #expect(session.marks.map(\.number) == [1, 2, 3])
            #expect(session.marks.map(\.atMs) == [4_200, 5_600, 15_000])
            #expect(session.marks[0].position != session.marks[1].position)
            #expect(session.frames.compactMap(\.mark) == [1, 2, 3])
            #expect(Set(session.frames.map(\.file)).count == 3)
        }
    }

    @Test func `the table jumps only after filters is opened`() {
        #expect(ShowRunsPage.tableTop(atMs: 15_150) == 200)
        #expect(ShowRunsPage.tableTop(atMs: 15_275) == 232)
        #expect(ShowRunsPage.tableTop(atMs: 15_400) == 264)
    }

    @Test func `with word timing a mark falls after its word`() throws {
        let session = ShowFixtures.runs().session(), transcript = try #require(session.transcript)
        let said = session.marks.map { mark -> String? in
            if case .during(let word) = transcript.place(atMs: mark.atMs) { word.text } else { nil }
        }
        #expect(said == ["this", "that?", "Filters."])
        #expect(transcript.place(atMs: 0) == .beforeSpeech)
    }

    @Test func `with segments a mark falls in a segment and without timing nowhere`() {
        let segments = ShowTranscript(text: ShowFixtures.narration, timing: .segments, ranges: ShowFixtures.segments, durationMs: 24_000)
        #expect(segments.timing == .segments)
        #expect(segments.place(atMs: 4_200) == .during(ShowFixtures.segments[1]))
        #expect(segments.place(atMs: 5_600) == .during(ShowFixtures.segments[1]))
        #expect(ShowTranscript(untimed: ShowFixtures.narration).place(atMs: 4_200) == .unknown)
    }

    @Test func `events at the same millisecond always come in the same order`() {
        let word = ShowTextRange(offset: 0, text: "this", startMs: 500, endMs: 700)
        let first = ShowMark(number: 1, atMs: 500, position: nil), second = ShowMark(number: 2, atMs: 500, position: nil)
        let gap = ShowGap(source: .pointer, startMs: 500, endMs: 600)
        let chosen = ShowFrame(mark: nil, requestedMs: 500, capturedMs: 480, file: .fixture("frames/a.jpg"))
        let marked = ShowFrame(mark: 1, requestedMs: 500, capturedMs: 480, file: .fixture("frames/b.jpg"))
        let session = ShowSession(startedAtMs: 0, durationMs: 1_000, display: ShowRunsPage.display, speech: .transcribed,
                                  transcript: ShowTranscript(text: "this", timing: .words, ranges: [word], durationMs: 1_000),
                                  marks: [first, second], frames: [marked, chosen], gaps: [gap])
        #expect(session.events == [.gap(gap), .speech(word), .mark(first), .mark(second), .frame(chosen)])
    }

    @Test func `the canonical walkthrough reads in order`() {
        let session = ShowFixtures.runs().session()
        let line = session.events.compactMap { event -> String? in
            switch event {
            case .speech(let word): word.text
            case .mark(let mark): "[\(mark.number)]"
            case .gap, .frame: nil
            }
        }
        #expect(line.joined(separator: " ") == "I’m on the runs page. Can we move this [1] next to that? [2] Actually, leave them where they are. "
            + "Watch what happens when I open Filters. [3] See how the table jumps? That’s the only thing I want fixed.")
    }
}
