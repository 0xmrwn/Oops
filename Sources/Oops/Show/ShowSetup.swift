import AppKit
import OopsCore

/// What Show works with. In a release it is always this: the person's own screen, microphone, folder and clipboard. A
/// debug build can put others in their place (`ShowSetup.current`).
@MainActor struct ShowSetup {
    var root = URL.applicationSupportDirectory.appending(path: "oops/Show", directoryHint: .isDirectory)
    var clipboard = NSPasteboard.general
    var access: any ShowAccessSource = ShowSystemAccess()
    /// The folder and the clipboard aren't the person's, so neither is what is chosen meanwhile.
    var isTest = false
    /// It records by itself, whatever the person has in front and presses.
    var isScripted = false
    var target: () -> ShowTarget? = { ShowTarget.underPointer() }
    var mouse: @MainActor () -> CGPoint = { NSEvent.mouseLocation }
    var makeCapture: (ShowStore, @escaping ShowWalkthrough.Transcribe) -> any ShowCapture = { ShowWalkthrough(store: $0, transcribe: $1) }
    /// The handoff of a finished walkthrough as it is now.
    var recall: (ShowStore, String) async throws -> String? = { store, id in try await Task.detached { try store.handoff(id) }.value }
    var run: (ShowController) -> Void = { _ in }

    #if !DEBUG
    static var current: Self { Self() }
    #endif
}
