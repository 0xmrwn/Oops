#if DEBUG
import AppKit
import OopsCore
import Synchronization

/// Debug builds only: `-DebugShowScript <file.json>` records a real walkthrough of one display with nobody at the Mac
/// disturbed. The pointer, the presses and the voice come from the file, the walkthrough goes to a folder and a
/// clipboard of its own, and what happens is written down with its time. The display can be a virtual one
/// (`fixtures/show/virtual-display.m`).
///
///     {"display": "Oops Test", "folder": "/tmp/run", "voice": "/tmp/voice.wav",
///      "steps": [{"at": 0, "x": 0.5, "y": 0.4}, {"at": 0.5, "do": "press"}, {"at": 4, "do": "mark"}, {"at": 9, "do": "press"}]}
///
/// `do` is press, mark, discard or copy. `x` and `y` are where the pointer is by then, as parts of the display. The
/// folder gets `Show`, the store, and `events.jsonl`, whose last event is done. The movie shows no pointer: the system
/// only draws the real one.
@MainActor final class ShowScript {
    struct Plan: Decodable {
        struct Step: Decodable {
            let at: Double
            let `do`: String?
            let x, y: Double?
        }

        let display, folder: String
        let voice: String?
        let steps: [Step]
    }

    let plan: Plan
    let clipboard = NSPasteboard.withUniqueName()
    var root: URL { URL(filePath: plan.folder, directoryHint: .isDirectory).appending(path: "Show", directoryHint: .isDirectory) }
    /// The pointer in Core Graphics' global points.
    private nonisolated let place = Mutex(CGPoint.zero)
    private let began = Date()

    init?(_ path: String?) {
        guard let path else { return nil }
        // Going on without it would record the display the person is on.
        guard let data = FileManager.default.contents(atPath: path), let plan = try? JSONDecoder().decode(Plan.self, from: data)
        else { fatalError("no walkthrough script in \(path)") }
        self.plan = plan
        try? FileManager.default.createDirectory(at: URL(filePath: plan.folder), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: events.path, contents: nil)
    }

    /// Nothing when two displays have that name: one of them could be the one the person is on.
    var target: ShowTarget? {
        let named = NSScreen.screens.filter { $0.localizedName == plan.display }
        return named.count == 1 ? ShowTarget.on(named[0]) : nil
    }

    nonisolated var pointer: CGPoint { place.withLock { $0 } }

    /// The pointer as AppKit counts, from the bottom of the main display.
    var mouse: CGPoint { CGPoint(x: pointer.x, y: CGDisplayBounds(CGMainDisplayID()).height - pointer.y) }

    /// The plan's file, or the microphone without one.
    var voice: any DictationAudioSource { plan.voice.map { DictationAudioFile(url: URL(filePath: $0)) } ?? DictationMicrophone() }

    func run(_ show: ShowController) {
        Task {
            // The capsule's panel and the shortcuts settle first.
            try? await Task.sleep(for: .seconds(1))
            guard let bounds = target?.frame else { return note("no such display, or more than one") }
            let start = ContinuousClock.now
            var from = CGPoint(x: bounds.midX, y: bounds.midY)
            place.withLock { [from] in $0 = from }
            let watching = watch(show)
            for step in plan.steps {
                if let x = step.x, let y = step.y {
                    let to = CGPoint(x: bounds.minX + bounds.width * x, y: bounds.minY + bounds.height * y)
                    await glide(from: from, to: to, until: start + .seconds(step.at))
                    from = to
                } else {
                    try? await Task.sleep(until: start + .seconds(step.at))
                }
                guard let command = step.do else { continue }
                note(command)
                switch command {
                case "press": show.toggle()
                case "mark": show.perform(.mark)
                case "discard": show.perform(.discard)
                case "copy": show.copyAgain()
                default: note("unknown step")
                }
            }
            // The last step's outcome, and the copy that follows it.
            while [.starting, .recording, .finalizing].contains(show.take.phase) { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .seconds(1))
            watching.cancel()
            note("done")
        }
    }

    /// Moves in a straight line over the last 0.4 s before `end`.
    private func glide(from: CGPoint, to: CGPoint, until end: ContinuousClock.Instant) async {
        try? await Task.sleep(until: end - .milliseconds(400))
        for step in 1...24 {
            let part = CGFloat(step) / 24
            place.withLock { $0 = CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part) }
            try? await Task.sleep(until: end - .milliseconds(400 - 400 * step / 24))
        }
    }

    /// Notes each phase and each change of the clipboard.
    private func watch(_ show: ShowController) -> Task<Void, Never> {
        Task {
            var phase = show.take.phase, count = clipboard.changeCount
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                if show.take.phase != phase { phase = show.take.phase; note("\(phase)") }
                if clipboard.changeCount != count { count = clipboard.changeCount; note("copied: " + (clipboard.string(forType: .string) ?? "")) }
            }
        }
    }

    private var events: URL { URL(filePath: plan.folder).appending(path: "events.jsonl") }

    private func note(_ event: String) {
        guard let line = try? JSONEncoder().encode(["t": String(format: "%.3f", Date().timeIntervalSince(began)), "event": event]),
              let file = try? FileHandle(forWritingTo: events) else { return }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: line + Data("\n".utf8))
        try? file.close()
    }
}
#endif
