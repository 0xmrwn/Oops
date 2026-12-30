import AppKit
import SwiftUI

/// A line round the display as its recording begins, gone within a second and a half: which of several displays is
/// recorded, told on the display itself.
@MainActor final class ShowOutline {
    private var window: NSWindow?

    func flash(on screen: NSScreen) {
        window?.orderOut(nil)
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.ignoresMouseEvents = true; window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        window.setAccessibilityElement(false)
        window.contentView = NSHostingView(rootView: ShowOutlineView())
        window.setFrame(screen.frame, display: false)
        window.orderFrontRegardless()
        self.window = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak window] in
            window?.orderOut(nil)
            if self?.window === window { self?.window = nil }
        }
    }
}

/// White inside a soft dark edge, to show over any page.
private struct ShowOutlineView: View {
    @State private var shown = false

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(.white, lineWidth: 3)
            .shadow(color: .black.opacity(0.55), radius: 3)
            .padding(4)
            .opacity(shown ? 0.95 : 0)
            .ignoresSafeArea()
            .task {
                withAnimation(.easeOut(duration: 0.18)) { shown = true }
                // Set apart from the first change, or the two make one and the line never shows.
                try? await Task.sleep(for: .milliseconds(800))
                withAnimation(.easeIn(duration: 0.5)) { shown = false }
            }
    }
}
