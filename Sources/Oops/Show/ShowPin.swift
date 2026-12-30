import AppKit
import SwiftUI

/// A mark's pin: a ring round the spot, which stays in sight, with the number beside it. In points, so it is the same
/// size on the display and in a picture of it.
enum ShowPin {
    static let ring: CGFloat = 13
    static let chip: CGFloat = 11
    /// From the spot to the middle of the number.
    private static let reach: CGFloat = 25

    /// Where the number goes: up and to the right, or towards the inside where the display ends.
    static func number(at spot: CGPoint, in size: CGSize) -> CGPoint {
        let x = spot.x + reach + chip > size.width ? -reach : reach, y = spot.y - reach - chip < 0 ? reach : -reach
        return CGPoint(x: spot.x + x * 0.8, y: spot.y + y * 0.8)
    }

    /// `image` with the pin at `spot`, in its pixels from the top-left corner; `scale` is its pixels per point.
    static func draw(_ mark: Int, on image: CGImage, at spot: CGPoint, scale: CGFloat) -> CGImage? {
        let size = CGSize(width: image.width, height: image.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(origin: .zero, size: size))
        // Core Graphics counts up from the bottom.
        func circle(_ centre: CGPoint, _ radius: CGFloat) -> CGRect {
            CGRect(x: centre.x - radius * scale, y: size.height - centre.y - radius * scale, width: 2 * radius * scale, height: 2 * radius * scale)
        }
        for (colour, width) in [(CGColor(gray: 0, alpha: 0.75), 5.0), (CGColor(gray: 1, alpha: 1), 2.5)] {
            context.setStrokeColor(colour); context.setLineWidth(width * scale)
            context.strokeEllipse(in: circle(spot, ring))
        }
        let points = CGSize(width: size.width / scale, height: size.height / scale)
        let middle = number(at: CGPoint(x: spot.x / scale, y: spot.y / scale), in: points)
        let centre = CGPoint(x: middle.x * scale, y: middle.y * scale)
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fillEllipse(in: circle(centre, chip + 1.5))
        context.setFillColor(CGColor(gray: 0.08, alpha: 1)); context.fillEllipse(in: circle(centre, chip))
        let text = NSAttributedString(string: String(mark), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize(mark) * scale, weight: .bold), .foregroundColor: NSColor.white,
        ])
        let line = CTLineCreateWithAttributedString(text), bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: centre.x - bounds.midX, y: size.height - centre.y - bounds.midY)
        CTLineDraw(line, context)
        return context.makeImage()
    }

    static func fontSize(_ mark: Int) -> CGFloat { mark < 10 ? 13 : mark < 100 ? 11.5 : 8.5 }
}

/// The pin shown where a mark was just made, for a moment: nothing can be pressed on it, and it is never recorded.
@MainActor final class ShowPinFlash {
    private static let side: CGFloat = 92
    private var window: NSWindow?

    func flash(_ mark: Int, at pointer: CGPoint, on screen: NSScreen) {
        window?.orderOut(nil)
        let frame = CGRect(x: pointer.x - Self.side / 2, y: pointer.y - Self.side / 2, width: Self.side, height: Self.side)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.ignoresMouseEvents = true; window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        window.setAccessibilityElement(false)
        // The number's side is chosen on the whole display, then told from the middle of this window.
        let spot = CGPoint(x: pointer.x - screen.frame.minX, y: screen.frame.maxY - pointer.y)
        let number = ShowPin.number(at: spot, in: screen.frame.size)
        window.contentView = NSHostingView(rootView: ShowPinView(mark: mark, number: CGSize(width: number.x - spot.x, height: number.y - spot.y)))
        window.setFrame(frame, display: false)
        window.orderFrontRegardless()
        self.window = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self, weak window] in
            window?.orderOut(nil)
            if self?.window === window { self?.window = nil }
        }
    }
}

private struct ShowPinView: View {
    let mark: Int
    let number: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var landed = false

    var body: some View {
        ZStack {
            Circle().stroke(.black.opacity(0.75), lineWidth: 5).frame(width: 2 * ShowPin.ring, height: 2 * ShowPin.ring)
            Circle().stroke(.white, lineWidth: 2.5).frame(width: 2 * ShowPin.ring, height: 2 * ShowPin.ring)
            Text(String(mark))
                .font(.system(size: ShowPin.fontSize(mark), weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 2 * ShowPin.chip, height: 2 * ShowPin.chip)
                .background(Circle().fill(Color(white: 0.08)))
                .background(Circle().fill(.white).padding(-1.5))
                .offset(number)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scaleEffect(landed || reduceMotion ? 1 : 1.35)
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.12)) { shown = true }
            withAnimation(.spring(duration: 0.22, bounce: 0.2)) { landed = true }
        }
        .task {
            try? await Task.sleep(for: .seconds(0.75))
            withAnimation(.easeIn(duration: 0.3)) { shown = false }
        }
    }
}
