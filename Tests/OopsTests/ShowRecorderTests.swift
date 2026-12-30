@preconcurrency import AVFoundation
@testable import Oops
import OopsCore
import Synchronization
import Testing

/// The recorder itself, with a drawn display and a generated voice: what it keeps, and what is left when it can't.
@Suite(.oneRecordingAtATime) @MainActor struct ShowRecorderTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "show-\(UUID().uuidString)")
    private let screen = FakeScreen(), voice = FakeVoice()
    private let target = ShowTarget(id: 1, name: "Display", display: ShowDisplay(
        bounds: ShowRect(x: 0, y: 0, width: 640, height: 360), pixelWidth: 640, pixelHeight: 360
    ))

    private func recorder(patience: Duration = .seconds(5)) -> ShowRecorder {
        ShowRecorder(folder: folder, screen: screen, source: voice, pointer: ShowPointerRecorder { CGPoint(x: 320, y: 90) }, patience: patience)
    }

    private var isGone: Bool { !FileManager.default.fileExists(atPath: folder.path) }

    /// Nothing is left on: neither the display nor the microphone.
    private func expectReleased() async throws {
        for _ in 0..<300 where screen.isRunning || voice.isOpen { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!screen.isRunning)
        #expect(!voice.isOpen)
    }

    @Test func `a take becomes one private movie with a picture and a voice from start to end`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder()
        try await recorder.start(on: target) { _ in Issue.record("ended by itself") }
        try await Task.sleep(for: .milliseconds(1_200))
        #expect(recorder.level() > 0.1)
        recorder.mark(1)
        try await Task.sleep(for: .milliseconds(100))
        recorder.mark(2)
        try await recorder.finish()
        try await expectReleased()

        let recording = try #require(recorder.recording)
        #expect(recording.durationMs >= 1_200)
        #expect(recording.marks.map(\.number) == [1, 2])
        #expect(recording.marks.map(\.position) == [ShowPoint(x: 0.5, y: 0.25), ShowPoint(x: 0.5, y: 0.25)])
        #expect(recording.frames.map(\.mark) == [1, 2], "a mark made as it stops has its picture too")
        #expect(recording.pointer.map(\.position) == [ShowPoint(x: 0.5, y: 0.25)], "it never moved")
        let mode = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
        let asset = AVURLAsset(url: recording.file)
        #expect(try await asset.load(.isPlayable))
        for type in [AVMediaType.video, .audio] {
            let tracks = try await asset.loadTracks(withMediaType: type)
            #expect(tracks.count == 1)
            let range = try await #require(tracks.first).load(.timeRange)
            #expect(range.start.seconds < 0.15, "\(type.rawValue) starts at \(range.start.seconds)")
            #expect(abs(range.end.seconds - Double(recording.durationMs) / 1_000) < 0.15, "\(type.rawValue) ends at \(range.end.seconds)")
        }
    }

    @Test func `both devices are let go of before the last pictures are written`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder()
        try await recorder.start(on: target) { _ in }
        try await Task.sleep(for: .milliseconds(200))
        for number in 1...40 { recorder.mark(number) }
        try await recorder.finish()
        try await expectReleased()
        let recording = try #require(recorder.recording)
        #expect(recording.frames.count == 40)
        let released = try #require(voice.closedAt)
        let last = try #require(FileManager.default.attributesOfItem(atPath: folder.appending(path: "details/mark-40.png").path)[.creationDate] as? Date)
        #expect(released < last)
    }

    @Test func `a microphone that goes away comes back in the same take`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder()
        try await recorder.start(on: target) { _ in Issue.record("ended by itself") }
        try await Task.sleep(for: .milliseconds(300))
        voice.lose()
        for _ in 0..<300 where voice.opens < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(voice.opens == 2)
        try await Task.sleep(for: .milliseconds(300))
        try await recorder.finish()
        let recording = try #require(recorder.recording)
        let track = try #require(try await AVURLAsset(url: recording.file).loadTracks(withMediaType: .audio).first)
        #expect(abs(try await track.load(.timeRange).end.seconds - Double(recording.durationMs) / 1_000) < 0.15, "the gap keeps its length")
    }

    @Test func `a microphone or a display that won't open fails the start and leaves nothing`() async throws {
        voice.refuses = true
        await #expect(throws: ShowFailure.microphone) { try await recorder().start(on: target) { _ in } }
        #expect(isGone)
        #expect(screen.starts == 0)

        voice.refuses = false; screen.refuses = true
        await #expect(throws: ShowFailure.screen) { try await recorder().start(on: target) { _ in } }
        #expect(isGone)
        try await expectReleased()
    }

    @Test func `a display that sends no picture fails the start and leaves nothing`() async throws {
        screen.isBlank = true
        await #expect(throws: ShowFailure.screen) { try await recorder(patience: .milliseconds(200)).start(on: target) { _ in } }
        #expect(isGone)
        try await expectReleased()
    }

    @Test func `a discard deletes the take, while it starts, records or is written`() async throws {
        screen.isBlank = true
        let starting = recorder()
        let start = Task { try await starting.start(on: target) { _ in } }
        for _ in 0..<300 where !screen.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        starting.cancel()
        await #expect(throws: ShowFailure.self) { try await start.value }
        #expect(isGone)
        try await expectReleased()

        screen.isBlank = false
        let recording = recorder()
        try await recording.start(on: target) { _ in Issue.record("told of a discard") }
        recording.cancel(); recording.cancel()
        #expect(isGone)
        try await expectReleased()

        let writing = recorder()
        try await writing.start(on: target) { _ in }
        try await Task.sleep(for: .milliseconds(200))
        let finish = Task { try? await writing.finish() }
        await Task.yield()
        writing.cancel()
        await finish.value
        #expect(isGone)
        #expect(writing.recording == nil)
        try await expectReleased()
    }

    @Test func `a display that goes away tells once, and what was recorded can be kept`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var ends: [ShowFailure?] = []
        let recorder = recorder()
        try await recorder.start(on: target) { ends.append($0) }
        try await Task.sleep(for: .milliseconds(300))
        screen.unplug(); screen.unplug()
        for _ in 0..<300 where ends.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(ends == [nil])
        try await recorder.finish()
        #expect(recorder.recording != nil)
        try await expectReleased()
    }

    @Test func `a display that goes away right after its first picture fails the start`() async throws {
        screen.leavesAtOnce = true
        await #expect(throws: ShowFailure.screen) { try await recorder().start(on: target) { _ in Issue.record("told as if recording") } }
        #expect(isGone)
        try await expectReleased()
    }

    @Test func `a folder that can't be made fails before anything is turned on`() async throws {
        try Data().write(to: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let inside = ShowRecorder(folder: folder.appending(path: "take"), screen: screen, source: voice)
        await #expect(throws: ShowFailure.saving) { try await inside.start(on: target) { _ in } }
        #expect(screen.starts == 0 && voice.opens == 0)
    }
}

/// A display that shows a new grey every 40 ms.
final class FakeScreen: ShowScreenSource {
    private struct State { var refuses = false, isBlank = false, leavesAtOnce = false, starts = 0; var task: Task<Void, Never>?; var stopped: (@Sendable () -> Void)? }
    private let state = Mutex(State())
    var refuses: Bool { get { state.withLock { $0.refuses } } set { state.withLock { $0.refuses = newValue } } }
    var isBlank: Bool { get { state.withLock { $0.isBlank } } set { state.withLock { $0.isBlank = newValue } } }
    var leavesAtOnce: Bool { get { state.withLock { $0.leavesAtOnce } } set { state.withLock { $0.leavesAtOnce = newValue } } }
    var starts: Int { state.withLock { $0.starts } }
    var isRunning: Bool { state.withLock { $0.task != nil } }

    func start(_: ShowTarget, frame: @escaping ShowPictures, clean: @escaping ShowPictures, stopped: @escaping @Sendable () -> Void) async throws {
        try state.withLock { state in
            state.starts += 1
            if state.refuses { throw CocoaError(.featureUnsupported) }
            let isBlank = state.isBlank
            if state.leavesAtOnce { stopped() }
            state.stopped = stopped
            state.task = Task.detached {
                var shade: Int32 = 0
                while !Task.isCancelled {
                    if !isBlank, let picture = Self.picture(shade) { let now = CaptureInstant.now(); frame(picture, now); clean(picture, now) }
                    shade = (shade + 8) % 256
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
        }
    }

    func stop() async {
        let task = state.withLock { state in defer { state.task = nil }; return state.task }
        task?.cancel()
        await task?.value
    }

    func unplug() { state.withLock { $0.stopped }?() }

    private static func picture(_ shade: Int32) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        guard let made else { return nil }
        CVPixelBufferLockBaseAddress(made, [])
        memset(CVPixelBufferGetBaseAddress(made), shade, CVPixelBufferGetDataSize(made))
        CVPixelBufferUnlockBaseAddress(made, [])
        return made
    }
}

/// A microphone that hears a steady tone at 48 kHz.
final class FakeVoice: DictationAudioSource {
    private struct State { var refuses = false, opens = 0; var closedAt: Date?; var player: Player? }
    private final class Player: Sendable { let stopped = Atomic(false), lost = Atomic(false); let done = DispatchSemaphore(value: 0) }
    private let state = Mutex(State())
    var refuses: Bool { get { state.withLock { $0.refuses } } set { state.withLock { $0.refuses = newValue } } }
    var opens: Int { state.withLock { $0.opens } }
    var closedAt: Date? { state.withLock { $0.closedAt } }
    var isOpen: Bool { state.withLock { $0.player != nil } }

    func open(into ring: DictationAudioRing) throws(DictationAudioError) -> Double {
        close()
        let player = try state.withLock { state throws(DictationAudioError) in
            if state.refuses { throw .noInput }
            state.opens += 1
            let player = Player()
            state.player = player
            return player
        }
        Thread.detachNewThread {
            defer { player.done.signal() }
            // As a device does, it keeps its own pace: a machine too busy to wake it gets its blocks late, not fewer.
            var through = CaptureInstant.now() + .milliseconds(10), isStopped = false
            while !isStopped {
                Thread.sleep(forTimeInterval: 0.01)
                isStopped = player.stopped.load(ordering: .acquiring)
                if player.lost.load(ordering: .acquiring) { return ring.end() }
                let now = CaptureInstant.now()
                while through <= now {
                    _ = ring.write(frames: 480, capturedThrough: through) { 0.5 * sin(Float($0) * 2 * .pi / 48) }
                    through += .milliseconds(10)
                }
            }
        }
        return 48_000
    }

    func close() {
        guard let player = state.withLock({ state in defer { state.player = nil }; return state.player }) else { return }
        player.stopped.store(true, ordering: .releasing)
        player.done.wait()
        state.withLock { $0.closedAt = Date() }
    }

    func lose() { state.withLock { $0.player }?.lost.store(true, ordering: .releasing) }
}
