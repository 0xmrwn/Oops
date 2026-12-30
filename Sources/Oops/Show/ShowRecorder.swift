import AppKit
import CoreVideo
import OopsCore
import OSLog
import Synchronization

/// Records one walkthrough into a folder of its own that only this person can read: the display and the voice in one
/// movie, on one clock that starts at the first picture.
@MainActor final class ShowRecorder {
    /// What a finished walkthrough left.
    struct Recording {
        let file: URL
        let clock: ShowClock
        let durationMs: Int
        let movie: ShowMovieWriter.Summary
        let marks: [ShowMark]
        let frames: [ShowFrame]
        let pointer: [ShowPointerSample]
        let narration: ShowNarrationAudio
        /// Where voice is missing.
        let gaps: [ShowGap]
    }

    private static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")
    private let folder: URL
    private let screen: any ShowScreenSource
    private let microphone: ShowMicrophone
    private let patience: Duration
    private let pointer: ShowPointerRecorder
    private let intake = ShowIntake()
    private var stills: ShowStills?
    private var display: ShowDisplay?
    private var marks: [ShowMark] = []
    private var writer: ShowMovieWriter?
    private var clock: ShowClock?
    private var ended: (@MainActor (ShowFailure?) -> Void)?
    private var isCancelled = false
    /// The display went away, maybe before there was anyone to tell.
    private var isScreenGone = false
    private(set) var recording: Recording?

    /// `folder` must not exist yet. `patience` is how long the display has to send its first picture.
    init(folder: URL, screen: any ShowScreenSource = ShowScreenStream(), source: any DictationAudioSource = DictationMicrophone(),
         pointer: ShowPointerRecorder = ShowPointerRecorder(), patience: Duration = .seconds(5)) {
        self.folder = folder; self.screen = screen; self.pointer = pointer; self.patience = patience
        microphone = ShowMicrophone(source: source)
    }

    var level: @Sendable () -> Float { { [microphone] in microphone.level } }

    func start(on target: ShowTarget, ended: @escaping @MainActor (ShowFailure?) -> Void) async throws(ShowFailure) {
        do throws(ShowFailure) {
            try await open(target, ended: ended)
        } catch {
            // Whatever did open goes, even when the discard came first.
            cancel()
            throw error
        }
    }

    private func open(_ target: ShowTarget, ended: @escaping @MainActor (ShowFailure?) -> Void) async throws(ShowFailure) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch { throw .saving }
        let asked = CaptureInstant.now()
        do { try await microphone.open { [intake] in intake.heard($0, through: $1) } } catch {
            Self.log.error("microphone failed: \(String(describing: error), privacy: .public)")
            throw .microphone
        }
        try proceed()
        let stills = ShowStills(folder: folder, display: target.display)
        self.stills = stills
        do {
            try await screen.start(target, frame: { [intake] in intake.shown($0, at: $1) }, clean: { stills.shown($0, at: $1) }, stopped: { [weak self] in
                Task { @MainActor in self?.isScreenGone = true; self?.end(nil) }
            })
        } catch {
            Self.log.error("screen failed: \(String(describing: error), privacy: .public)")
            throw error as? ShowFailure ?? .screen
        }
        try proceed()
        guard let first = await intake.first(within: patience) else { throw .screen }
        try proceed()
        // A display that hasn't changed for a while sends a picture from before the press.
        let clock = ShowClock(origin: max(first, asked)), file = file, movie = ShowMovie(display: target.display)
        let made = await Task.detached { [weak self] in
            Result { try ShowMovieWriter(url: file, movie: movie, clock: clock) { Task { @MainActor in self?.end(.saving) } } }
        }.value
        guard case .success(let writer) = made else { throw .saving }
        self.writer = writer
        try proceed()
        self.clock = clock; self.ended = ended; display = target.display
        intake.begin(writer)
        stills.begin(clock)
        pointer.start(clock, on: target.display)
    }

    func mark(_ number: Int) {
        let instant = CaptureInstant.now()
        guard let clock, let display, let atMs = clock.milliseconds(at: instant) else { return }
        let mark = ShowMark(number: number, atMs: atMs, position: pointer.location().flatMap(display.point(atGlobal:)))
        marks.append(mark)
        stills?.mark(mark, at: instant)
    }

    func finish() async throws(ShowFailure) {
        guard let writer, let clock else { throw .saving }
        ended = nil
        let end = CaptureInstant.now(), positions = pointer.stop()
        let durationMs = clock.milliseconds(at: end) ?? 0
        // Both are let go of first: writing the pictures can take longer, and nobody is recording anymore.
        async let isStopped: Void = screen.stop()
        await microphone.close(at: end)
        await isStopped
        let frames = await stills?.finish(durationMs: durationMs) ?? []
        let movie = try await writer.finish(at: end)
        guard !isCancelled else { return }
        let narration = intake.close()
        recording = Recording(file: file, clock: clock, durationMs: durationMs, movie: movie, marks: marks, frames: frames,
                              pointer: positions.filter { $0.atMs <= durationMs }, narration: narration,
                              gaps: narration.gaps(clock: clock, durationMs: durationMs, isWhole: true))
        Self.log.notice("recorded ms=\(durationMs, privacy: .public) frames=\(movie.frames, privacy: .public) dropped=\(movie.dropped, privacy: .public)")
    }

    func cancel() {
        isCancelled = true
        ended = nil
        intake.close()
        microphone.cancel()
        pointer.stop()
        stills?.cancel()
        Task { [screen] in await screen.stop() }
        writer?.cancel()
        try? FileManager.default.removeItem(at: folder)
    }

    private var file: URL { folder.appending(path: "recording.mp4") }

    private func proceed() throws(ShowFailure) { if isCancelled || isScreenGone { throw .screen } }

    private func end(_ failure: ShowFailure?) {
        defer { ended = nil }
        ended?(failure)
    }
}

/// Takes in pictures and voice from their own threads: held until the movie begins, then handed to it.
final class ShowIntake: Sendable {
    private struct State {
        var writer: ShowMovieWriter?
        var isClosed = false
        nonisolated(unsafe) var newest: CVPixelBuffer?
        var newestAt: CaptureInstant?
        var firstAt: CaptureInstant?
        var voice: [(block: [Float], through: CaptureInstant)] = []
        /// All of it, for the transcript.
        var narration = ShowNarrationAudio()
    }

    private let state = Mutex(State())

    func shown(_ picture: CVPixelBuffer, at instant: CaptureInstant) {
        nonisolated(unsafe) let picture = picture
        state.withLock { state in
            guard !state.isClosed else { return }
            if let writer = state.writer { return writer.append(picture, at: instant) }
            state.newest = picture; state.newestAt = instant
            if state.firstAt == nil { state.firstAt = instant }
        }
    }

    func heard(_ block: [Float], through: CaptureInstant) {
        state.withLock { state in
            guard !state.isClosed else { return }
            state.narration.append(block, capturedThrough: through)
            if let writer = state.writer { writer.append(block, capturedThrough: through) } else { state.voice.append((block, through)) }
        }
    }

    /// When the first picture was on the display; nil when none came in time.
    func first(within patience: Duration) async -> CaptureInstant? {
        let deadline = ContinuousClock.now + patience
        while ContinuousClock.now < deadline {
            let (first, isClosed) = state.withLock { ($0.firstAt, $0.isClosed) }
            if first != nil || isClosed { return first }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }

    /// The movie opens on what the display shows now, with the voice since its first picture.
    func begin(_ writer: ShowMovieWriter) {
        state.withLock { state in
            guard !state.isClosed else { return }
            state.writer = writer
            if let newest = state.newest, let at = state.newestAt { writer.append(newest, at: at) }
            state.newest = nil
            for (block, through) in state.voice { writer.append(block, capturedThrough: through) }
            state.voice = []
        }
    }

    /// Takes nothing more, and lets go of the voice heard so far.
    @discardableResult func close() -> ShowNarrationAudio {
        state.withLock { state in
            let narration = state.narration
            state = State(); state.isClosed = true
            return narration
        }
    }
}
