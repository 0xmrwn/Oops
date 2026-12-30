import Foundation
import OopsCore
import OSLog

/// One walkthrough from the key press to a finished folder in the store: recorded, transcribed, then published whole.
@MainActor final class ShowWalkthrough: ShowCapture {
    /// Gives the words of a narration, or nil when no speech model on this Mac can.
    typealias Transcribe = @MainActor (_ samples: [Float]) async throws -> SpeechTranscription?

    private nonisolated static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")
    /// A few minutes of video. With less to spare it would stop in the middle.
    private nonisolated static let room = 500_000_000

    private let store: ShowStore
    private let transcribe: Transcribe
    private let record: @MainActor (URL) -> ShowRecorder
    private var recorder: ShowRecorder?
    private var draft: ShowDraft?
    private var display: ShowDisplay?
    private var startedAtMs = 0
    private var isCancelled = false
    private(set) var session: ShowSession?
    /// Runs once the walkthrough is among the finished ones.
    var published: () -> Void = {}

    init(store: ShowStore, transcribe: @escaping Transcribe, record: @escaping @MainActor (URL) -> ShowRecorder = { ShowRecorder(folder: $0) }) {
        self.store = store; self.transcribe = transcribe; self.record = record
    }

    var level: @Sendable () -> Float {
        if let recorder { return recorder.level }
        return { 0 }
    }

    func start(on target: ShowTarget, ended: @escaping @MainActor (ShowFailure?) -> Void) async throws(ShowFailure) {
        let store = store
        let draft = await Task.detached(priority: .userInitiated) { Self.draft(in: store) }.value
        guard let draft else { throw .saving }
        guard !isCancelled else { discard(draft); throw .screen }
        self.draft = draft; display = target.display
        let recorder = record(draft.folder)
        self.recorder = recorder
        do throws(ShowFailure) { try await recorder.start(on: target, ended: ended) } catch { cancel(); throw error }
        startedAtMs = ShowStore.now()
    }

    func mark(_ number: Int) { recorder?.mark(number) }

    func finish() async throws(ShowFailure) -> ShowFinished {
        guard let recorder, let draft, let display else { throw .saving }
        try await recorder.finish()
        guard !isCancelled, let recording = recorder.recording else { throw .saving }
        let narration = await narration(recording.narration.samples)
        guard !isCancelled else { throw .saving }
        let session: ShowSession
        do {
            session = try await ShowPackage(recording: recording, narration: narration, display: display, startedAtMs: startedAtMs).publish(draft)
        } catch {
            // Its kind and nothing else: a message could name a file.
            Self.log.error("could not publish: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            throw .saving
        }
        // Discarded in the instant it was published: `cancel` has deleted it.
        guard !isCancelled else { throw .saving }
        guard let handoff = ShowHandoff.text(session, in: store.url(of: session.id)) else { cancel(); throw .saving }
        self.session = session
        self.draft = nil; self.recorder = nil
        published()
        return ShowFinished(id: session.id, shortfall: session.shortfall, handoff: handoff)
    }

    func cancel() {
        isCancelled = true
        // It deletes what it wrote. The draft then has nothing left, or whatever came since.
        recorder?.cancel()
        if let draft { discard(draft) }
        recorder = nil; draft = nil
    }

    private func narration(_ samples: [Float]) async -> ShowPackage.Narration {
        guard !samples.isEmpty else { return .unavailable }
        do {
            return try await transcribe(samples).map(ShowPackage.Narration.heard) ?? .unavailable
        } catch {
            Self.log.error("transcription failed: \(String(describing: error), privacy: .public)")
            return .unavailable
        }
    }

    /// Room for a walkthrough, made by removing older ones if need be; nil when there is none.
    private nonisolated static func draft(in store: ShowStore) -> ShowDraft? {
        do {
            guard try store.cleanUp(needing: room).shortfallBytes == 0 else { log.error("no room on the disk"); return nil }
            return try store.begin()
        } catch {
            log.error("could not begin: \((error as NSError).code, privacy: .public)")
            return nil
        }
    }

    /// Deletes it before returning, since Oops may be about to quit: as a draft, or among the finished ones when it was
    /// published while this was being asked.
    private func discard(_ draft: ShowDraft) {
        do {
            do { try draft.discard() } catch ShowStoreError.notFound { try store.delete(draft.id) }
        } catch ShowStoreError.notFound {} catch {
            Self.log.error("could not discard: \((error as NSError).code, privacy: .public)")
        }
    }
}
