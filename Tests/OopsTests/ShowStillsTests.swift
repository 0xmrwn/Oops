import AppKit
import CoreVideo
@testable import Oops
import OopsCore
import Testing

/// A mark's pictures, from drawn displays: which one is taken, and what can still be read in it.
@Suite(.oneRecordingAtATime) struct ShowStillsTests {
    private static let colours: [(red: UInt8, green: UInt8, blue: UInt8)] = [(20, 20, 200), (200, 20, 20)]
    private let folder = FileManager.default.temporaryDirectory.appending(path: "show-\(UUID().uuidString)")
    private let origin = CaptureInstant(nanoseconds: 40_000_000_000)
    private func at(_ milliseconds: Int) -> CaptureInstant { origin + .milliseconds(milliseconds) }

    private func stills(_ display: ShowDisplay) throws -> ShowStills {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stills = ShowStills(folder: folder, display: display)
        stills.begin(ShowClock(origin: origin))
        return stills
    }

    private func display(_ width: Int, _ height: Int, scale: Double = 2) -> ShowDisplay {
        ShowDisplay(bounds: ShowRect(x: 0, y: 0, width: Double(width) / scale, height: Double(height) / scale), pixelWidth: width, pixelHeight: height)
    }

    @Test func `a mark keeps what it was made on, though the page changed at once and the walkthrough went on`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let stills = try stills(display(640, 400))
        stills.shown(try picture(640, 400, Self.colours[0]), at: at(100))
        stills.mark(ShowMark(number: 1, atMs: 500, position: ShowPoint(x: 0.5, y: 0.5)), at: at(500))
        stills.mark(ShowMark(number: 2, atMs: 501, position: ShowPoint(x: 0.5, y: 0.5)), at: at(501))
        stills.shown(try picture(640, 400, Self.colours[1]), at: at(510))
        stills.shown(try picture(640, 400, Self.colours[1]), at: at(2_000))
        let frames = await stills.finish()
        #expect(frames.map(\.mark) == [1, 2], "two marks on one picture stay two")
        #expect(frames.map(\.requestedMs) == [500, 501])
        #expect(frames.map(\.capturedMs) == [100, 100])
        for frame in frames {
            let clean = try bitmap(#require(frame.cleanFile))
            #expect(try #require(clean.colorAt(x: 10, y: 10)).blueComponent > 0.6)
        }
    }

    @Test func `a mark keeps its picture when the close-up can't be written`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let stills = try stills(display(640, 400))
        try Data().write(to: folder.appending(path: "details"))
        stills.shown(try picture(640, 400, Self.colours[0]), at: at(0))
        stills.mark(ShowMark(number: 1, atMs: 300, position: ShowPoint(x: 0.5, y: 0.5)), at: at(300))
        let frame = try #require(await stills.finish().first)
        #expect(frame.file.rawValue == "frames/mark-1.jpg" && frame.cleanFile != nil && frame.detail == nil)
        #expect(FileManager.default.fileExists(atPath: frame.file.url(in: folder).path))
    }

    @Test func `a one-pixel cable on a 4K display is whole in the detail, inside the pin's ring`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let display = display(3_840, 2_160), stills = try stills(display)
        // A red line down column 3,001, on grey.
        stills.shown(try picture(3_840, 2_160, (90, 90, 90), line: 3_001), at: at(0))
        let position = ShowPoint(x: 3_001.0 / 3_840, y: 700.0 / 2_160)
        stills.mark(ShowMark(number: 12, atMs: 300, position: position), at: at(300))
        let frame = try #require(await stills.finish().first)
        let detail = try #require(frame.detail), area = ShowDetailArea(around: position, on: display)
        #expect(detail.area == area.area)

        let part = try bitmap(detail.file)
        #expect((part.pixelsWide, part.pixelsHigh) == (area.width, area.height))
        let x = 3_001 - area.x, y = 700 - area.y
        for (column, isRed) in [(x - 1, false), (x, true), (x + 1, false)] {
            let colour = try #require(part.colorAt(x: column, y: y))
            #expect((colour.redComponent > 0.8 && colour.greenComponent < 0.2) == isRed, "column \(column)")
        }
        // The ring is on the detail, away from the spot.
        #expect(try #require(part.colorAt(x: x + Int(ShowPin.ring * 2), y: y)).greenComponent > 0.8)

        for file in [frame.file, try #require(frame.cleanFile)] {
            let whole = try bitmap(file)
            #expect((whole.pixelsWide, whole.pixelsHigh) == (3_840, 2_160))
        }
        // Nothing is drawn on the clean one: where the ring's white would be, it is still grey.
        let clean = try bitmap(#require(frame.cleanFile))
        #expect(try #require(clean.colorAt(x: 3_001 + Int(ShowPin.ring * 2), y: 700)).greenComponent < 0.5)
    }

    @Test func `a picture that came after its mark says so, within the walkthrough`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let stills = try stills(display(640, 400))
        stills.mark(ShowMark(number: 1, atMs: 10, position: nil), at: at(10))
        stills.shown(try picture(640, 400, Self.colours[0]), at: at(30))
        #expect(await stills.finish(durationMs: 100).first?.capturedMs == 30)
        #expect(await stills.finish(durationMs: 20).first?.capturedMs == 20)
    }

    @Test func `a burst of marks on one picture all get theirs, and one on a moving display stays bounded`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let display = display(1_920, 1_080), still = try stills(display)
        still.shown(try picture(1_920, 1_080, Self.colours[0]), at: at(0))
        for number in 1...12 { still.mark(ShowMark(number: number, atMs: 10, position: ShowPoint(x: 0.5, y: 0.5)), at: at(10)) }
        #expect(await still.finish().count == 12)

        let moving = try stills(display)
        for number in 1...30 {
            moving.shown(try picture(1_920, 1_080, Self.colours[number % 2]), at: at(number * 40))
            moving.mark(ShowMark(number: number, atMs: number * 40, position: ShowPoint(x: 0.5, y: 0.5)), at: at(number * 40))
        }
        let taken = await moving.finish().compactMap(\.mark)
        #expect(taken.count >= 6 && taken == taken.sorted())
    }

    @Test func `a pointer on another display still marks the moment`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let stills = try stills(display(640, 400))
        stills.shown(try picture(640, 400, Self.colours[0]), at: at(0))
        stills.mark(ShowMark(number: 1, atMs: 100, position: nil), at: at(100))
        let frame = try #require(await stills.finish().first)
        #expect(frame.detail == nil && frame.cleanFile == nil)
        #expect(try bitmap(frame.file).pixelsWide == 640)
    }

    @Test func `the number stays on the display at every corner`() {
        let size = CGSize(width: 1_440, height: 900)
        for spot in [CGPoint(x: 0, y: 0), CGPoint(x: 1_440, y: 0), CGPoint(x: 0, y: 900), CGPoint(x: 1_440, y: 900), CGPoint(x: 700, y: 400)] {
            let number = ShowPin.number(at: spot, in: size), r = ShowPin.chip
            #expect(CGRect(origin: .zero, size: size).contains(CGRect(x: number.x - r, y: number.y - r, width: 2 * r, height: 2 * r)), "\(spot)")
            #expect(hypot(number.x - spot.x, number.y - spot.y) > ShowPin.ring + ShowPin.chip, "clear of the ring")
        }
    }

    @Test func `a cancelled walkthrough gets no folder back`() async throws {
        let stills = try stills(display(640, 400))
        stills.shown(try picture(640, 400, Self.colours[0]), at: at(0))
        for number in 1...5 { stills.mark(ShowMark(number: number, atMs: 100, position: ShowPoint(x: 0.5, y: 0.5)), at: at(100)) }
        stills.cancel()
        try FileManager.default.removeItem(at: folder)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(await stills.finish().isEmpty)
    }

    private func bitmap(_ file: ShowPath) throws -> NSBitmapImageRep {
        try #require(NSBitmapImageRep(data: Data(contentsOf: file.url(in: folder))))
    }

    private func picture(_ width: Int, _ height: Int, _ colour: (red: UInt8, green: UInt8, blue: UInt8), line: Int? = nil) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &made)
        let buffer = try #require(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try #require(CVPixelBufferGetBaseAddress(buffer)), row = CVPixelBufferGetBytesPerRow(buffer)
        var pixel = [colour.blue, colour.green, colour.red, 255], red: [UInt8] = [0, 0, 255, 255]
        for y in 0..<height {
            memset_pattern4(base + y * row, &pixel, width * 4)
            if let line { memcpy(base + y * row + line * 4, &red, 4) }
        }
        return buffer
    }
}
