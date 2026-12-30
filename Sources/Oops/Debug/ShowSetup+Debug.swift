#if DEBUG
import AppKit
import OopsCore

/// Debug builds only: a script, a rehearsal or another folder in place of the person's own.
extension ShowSetup {
    static var current: Self {
        var setup = Self()
        // A forced access or failure is a rehearsal, which records nothing.
        let isRehearsal = DebugFlags.showAccess != nil || DebugFlags.showFails != nil
        // A rehearsal has a folder of its own: Settings can delete what is in it.
        if let folder = DebugFlags.showFolder ?? (isRehearsal ? ShowRehearsal.folder : nil) {
            setup.root = folder
            setup.clipboard = ShowRehearsal.clipboard
            setup.isTest = true
        }
        if let access = DebugFlags.showAccess.flatMap(ShowRehearsedAccess.init) { setup.access = access }
        if let script = ShowScript(DebugFlags.showScript) {
            setup.root = script.root
            setup.clipboard = script.clipboard
            setup.isTest = true
            setup.isScripted = true
            setup.target = { script.target }
            setup.mouse = { script.mouse }
            setup.makeCapture = { store, transcribe in
                ShowWalkthrough(store: store, transcribe: transcribe) {
                    ShowRecorder(folder: $0, screen: ShowScreenStream(showsPointer: false), source: script.voice, pointer: ShowPointerRecorder { script.pointer })
                }
            }
            setup.run = { script.run($0) }
        }
        if isRehearsal {
            setup.makeCapture = { _, _ in ShowRehearsal(failing: DebugFlags.showFails) }
            setup.recall = { _, _ in ShowRehearsal.handoff }
        }
        return setup
    }
}
#endif
