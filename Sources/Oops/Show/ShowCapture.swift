import AppKit
import OopsCore

/// The display a walkthrough records, chosen as it starts and kept to its end.
struct ShowTarget: Equatable {
    let id: CGDirectDisplayID
    let name: String
    let display: ShowDisplay

    /// Its place in Core Graphics' global points, from the top left as Accessibility's are.
    var frame: CGRect { CGRect(x: display.bounds.x, y: display.bounds.y, width: display.bounds.width, height: display.bounds.height) }

    var screen: NSScreen? { NSScreen.screens.first { $0.displayID == id } }

    /// The display the pointer is on.
    static func underPointer() -> ShowTarget? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }.flatMap(on)
    }

    static func on(_ screen: NSScreen) -> ShowTarget? {
        guard let id = screen.displayID, let mode = CGDisplayCopyDisplayMode(id) else { return nil }
        let bounds = CGDisplayBounds(id)
        return ShowTarget(id: id, name: screen.localizedName, display: ShowDisplay(
            bounds: ShowRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height),
            pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight
        ))
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}

/// A walkthrough that was written.
struct ShowFinished: Equatable {
    let id: String
    /// The most it lacks.
    let shortfall: ShowShortfall?
    /// What the person pastes to an agent.
    let handoff: String
}

/// What records one walkthrough: a display and the microphone together. One is made for each.
@MainActor protocol ShowCapture: AnyObject {
    /// The microphone's newest linear RMS level, read off the main thread.
    var level: @Sendable () -> Float { get }
    /// Returns once both are recording. `ended` tells, once, of a recording that can't go on: with nil, the display went
    /// away and what was recorded is still good.
    func start(on target: ShowTarget, ended: @escaping @MainActor (ShowFailure?) -> Void) async throws(ShowFailure)
    /// Keeps the moment and the place of a mark made now, with pictures of what was there.
    func mark(_ number: Int)
    /// Stops recording, and returns once the walkthrough is written.
    func finish() async throws(ShowFailure) -> ShowFinished
    /// Lets go of the display and the microphone at once and deletes whatever was recorded. Oops may be quitting, or
    /// `start` or `finish` still under way, and it may be called again.
    func cancel()
}
