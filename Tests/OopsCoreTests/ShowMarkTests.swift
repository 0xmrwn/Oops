import CoreGraphics
@testable import OopsCore
import Testing

struct ShowMarkTests {
    private let origin = CaptureInstant(nanoseconds: 70_000_000_000)
    private func at(_ milliseconds: Int) -> CaptureInstant { origin + .milliseconds(milliseconds) }

    // MARK: The picture

    @Test func `the picture is the last from before the mark, even one still on its way`() {
        var pick = ShowFramePick(moment: at(1_000), newest: ("old", at(900)))
        #expect(pick.offer("late", at: at(980)) == false)
        #expect(pick.offer("next page", at: at(1_020)) == true)
        #expect(pick.picked?.picture == "late")
        #expect(pick.picked?.at == at(980))
    }

    @Test func `a display that hasn't changed for long is still what was marked`() {
        #expect(ShowFramePick(moment: at(60_000), newest: ("still", at(0))).picked?.picture == "still")
    }

    @Test func `with nothing from before, the first after stands in`() {
        var pick = ShowFramePick<String>(moment: at(10), newest: nil)
        #expect(pick.picked == nil)
        #expect(pick.offer("first", at: at(30)) == true)
        #expect(pick.picked?.picture == "first")
        #expect(pick.offer("second", at: at(60)) == true)
        #expect(pick.picked?.picture == "first")
    }

    // MARK: The detail

    private func display(_ width: Int, _ height: Int, scale: Double = 2, x: Double = 0, y: Double = 0) -> ShowDisplay {
        ShowDisplay(bounds: ShowRect(x: x, y: y, width: Double(width) / scale, height: Double(height) / scale), pixelWidth: width, pixelHeight: height)
    }

    @Test func `the detail is centred on the mark and stays on the display at each corner`() {
        let display = display(3_840, 2_160)
        let middle = ShowDetailArea(around: ShowPoint(x: 0.5, y: 0.5), on: display)
        #expect((middle.x, middle.y, middle.width, middle.height) == (1_320, 630, 1_200, 900))
        for (point, x, y) in [(ShowPoint(x: 0, y: 0), 0, 0), (ShowPoint(x: 1, y: 0), 2_640, 0), (ShowPoint(x: 0, y: 1), 0, 1_260), (ShowPoint(x: 1, y: 1), 2_640, 1_260)] {
            let area = ShowDetailArea(around: point, on: display)
            #expect((area.x, area.y, area.width, area.height) == (x, y, 1_200, 900))
            #expect(area.area.isOnDisplay)
        }
    }

    @Test func `a display smaller than the detail is shown whole`() {
        let area = ShowDetailArea(around: ShowPoint(x: 0.9, y: 0.9), on: display(800, 600))
        #expect((area.x, area.y, area.width, area.height) == (0, 0, 800, 600))
        #expect(area.area == ShowRect(x: 0, y: 0, width: 1, height: 1))
    }

    // MARK: The pointer

    @Test func `a pointer that rests adds nothing and one that leaves the display is told`() {
        // To the left of the main display, so its points are negative.
        var track = ShowPointerTrack(clock: ShowClock(origin: origin), display: display(3_840, 2_160, x: -1_920, y: -200))
        track.add(CGPoint(x: -1_920, y: -200), at: CaptureInstant(nanoseconds: origin.nanoseconds - 1))
        #expect(track.samples.isEmpty, "before the start")
        for step in 0..<20 { track.add(CGPoint(x: -960, y: 340), at: at(step * 50)) }
        track.add(CGPoint(x: 10, y: 340), at: at(1_005))
        track.add(CGPoint(x: 500, y: 340), at: at(1_050))
        track.add(CGPoint(x: -1, y: 340), at: at(1_060))
        #expect(track.samples.map(\.atMs) == [0, 1_005, 1_060])
        #expect(track.samples[0].position == ShowPoint(x: 0.5, y: 0.5))
        #expect(track.samples[1].position == nil)
        #expect(track.samples[2].position != nil)
    }

    @Test func `samples have a pace, whatever the timer does`() {
        var track = ShowPointerTrack(clock: ShowClock(origin: origin), display: display(2_000, 1_000))
        for step in 0..<100 { track.add(CGPoint(x: step, y: 10), at: at(step * 10)) }
        #expect(track.samples.count <= 26)
    }

    @Test func `a walkthrough without end stays within its limit and keeps its whole length`() {
        var track = ShowPointerTrack(clock: ShowClock(origin: origin), display: display(2_000, 1_000), limit: 100)
        for step in 0..<5_000 { track.add(CGPoint(x: step % 1_000, y: 10), at: at(step * 50)) }
        #expect(track.samples.count <= 100)
        #expect(track.samples.first?.atMs == 0)
        #expect((track.samples.last?.atMs ?? 0) > 240_000)
        #expect(zip(track.samples, track.samples.dropFirst()).allSatisfy { $0.atMs < $1.atMs })
    }
}
