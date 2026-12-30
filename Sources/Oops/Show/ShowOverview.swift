import AppKit
import OopsCore

// One sheet of numbered pictures in time order, as Hex's (github.com/anomalyco/hex at c9dc162, `crates/capture/src/
// contact_sheet.rs` and `render/mark_badges.rs`; MIT, Copyright (c) 2026 Christopher Langton). It differs in drawing each
// pin again at the sheet's size, where the full picture's would be too small to read.

/// Draws a walkthrough's pictures side by side, each under its number and time.
enum ShowOverview {
    static func draw(_ session: ShowSession, in folder: URL) -> CGImage? {
        let aspect = Double(session.display.pixelWidth) / Double(session.display.pixelHeight)
        guard let sheet = ShowSheet(count: session.frames.count, aspect: aspect), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(sheet.size.width), height: Int(sheet.size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 0.12, alpha: 1))
        context.fill(CGRect(origin: .zero, size: sheet.size))
        let marks = Dictionary(uniqueKeysWithValues: session.marks.map { ($0.number, $0) })
        for (index, frame) in session.frames.prefix(ShowSheet.limit).enumerated() {
            // Core Graphics counts up from the bottom.
            var place = sheet.place(index)
            place.origin.y = sheet.size.height - place.maxY
            guard let picture = picture(frame, mark: frame.mark.flatMap { marks[$0] }, size: sheet.picture, in: folder) else { return nil }
            context.draw(picture, in: place)
            label(frame, above: place, in: context)
        }
        return context.makeImage()
    }

    private static func picture(_ frame: ShowFrame, mark: ShowMark?, size: CGSize, in folder: URL) -> CGImage? {
        let side = max(size.width, size.height)
        guard let mark, let position = mark.position, let clean = frame.cleanFile.flatMap({ ShowPictureFile.load($0, in: folder, side: side) }) else {
            return ShowPictureFile.load(frame.file, in: folder, side: side)
        }
        let spot = CGPoint(x: position.x * Double(clean.width), y: position.y * Double(clean.height))
        return ShowPin.draw(mark.number, on: clean, at: spot, scale: 1)
    }

    private static func label(_ frame: ShowFrame, above place: CGRect, in context: CGContext) {
        let size = 24.0, text = NSMutableAttributedString()
        if let mark = frame.mark {
            text.append(NSAttributedString(string: "[\(mark)]  ", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold), .foregroundColor: NSColor.white]))
        }
        text.append(NSAttributedString(string: ShowTime.text(frame.requestedMs), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular), .foregroundColor: NSColor(white: 0.8, alpha: 1),
        ]))
        context.textPosition = CGPoint(x: place.minX, y: place.maxY + 13)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
    }
}
