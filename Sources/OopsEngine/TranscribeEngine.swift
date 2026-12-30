import Dispatch
import Foundation
import OopsCore

/// Dictation's engine: transcribe.cpp on this Mac's GPU. Work runs on the engine's own serial queue, never on the
/// main actor or the cooperative pool: a first load in a new build blocks for seconds while Metal compiles.
/// The model is released `IdleRelease.after` its last use and reloaded on the next (about 0.1 s).
public actor TranscribeEngine: SpeechEngine {
    public struct IdleRelease: Sendable {
        public var after: Duration
        /// Returns once `after` has passed, or early when cancelled; tests pass their own.
        public var sleep: @Sendable (Duration) async -> Void

        public init(after: Duration, sleep: @escaping @Sendable (Duration) async -> Void = { _ = try? await Task.sleep(for: $0) }) {
            self.after = after
            self.sleep = sleep
        }

        /// GPU memory back within 30 s of the last dictation; the CPU's wake-ups stop sooner, at the keep-alive.
        public static let standard = IdleRelease(after: .seconds(20))
    }

    private nonisolated let queue = DispatchSerialQueue(label: "dev.0xmrwn.oops.engine", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let idleRelease: IdleRelease
    private let open: @Sendable (URL) throws(SpeechEngineError) -> any LoadedModel
    /// Kept across an idle release, so the next use can reload; forgotten by `unload`.
    private(set) var modelURL: URL?
    private(set) var model: any LoadedModel?
    /// The pending release, and which use it follows: a later use makes it stale.
    private(set) var idleTask: Task<Void, Never>?
    private var uses = 0
    /// The stream open on the model's session, which holds one at a time.
    var stream: OpenStream?
    /// Streams started so far, numbering each one, so a stream a newer one replaced feeds nothing.
    var streams = 0

    struct OpenStream {
        let id: Int
        let handle: TranscribeStream
        /// A feed failed: no more live words, though `finish` still writes the one-shot text.
        var failed = false
    }
    /// Set by `shutDown`: the process is exiting, so nothing loads again.
    private var shut = false

    public init(idleRelease: IdleRelease = .standard) {
        self.init(idleRelease: idleRelease) { url throws(SpeechEngineError) in try TranscribeModel(url: url) }
    }

    init(idleRelease: IdleRelease, open: @escaping @Sendable (URL) throws(SpeechEngineError) -> any LoadedModel) {
        self.idleRelease = idleRelease
        self.open = open
    }

    var holdsModel: Bool { model != nil }

    public func load(model url: URL) throws(SpeechEngineError) {
        unload()
        guard !shut else { throw .notLoaded }
        model = try open(url)
        modelURL = url
        releaseWhenIdle()
    }

    public func warmUp(model url: URL) throws(SpeechEngineError) {
        try load(model: url)
        // A second of silence: whatever it says (or refuses), the first run's setup is done.
        _ = try? model?.run([Float](repeating: 0, count: 16000), language: nil, vocabulary: nil)
    }

    public func transcribe(_ samples: [Float], language: String? = nil,
                           vocabulary: VocabularyDelivery? = nil) throws(SpeechEngineError) -> String {
        guard let modelURL, !shut else { throw .notLoaded }
        defer { releaseWhenIdle() }
        return try readyToRun(modelURL).run(samples, language: language, vocabulary: vocabulary)
    }

    // Async for the same reason as `startStream`: the protocol's default would win, and it has no times.
    public func transcribeTimed(_ samples: [Float], language: String? = nil,
                                vocabulary: VocabularyDelivery? = nil) async throws(SpeechEngineError) -> SpeechTranscription {
        try runTimed(samples, language: language, vocabulary: vocabulary)
    }

    func runTimed(_ samples: [Float], language: String?, vocabulary: VocabularyDelivery?) throws(SpeechEngineError) -> SpeechTranscription {
        guard let modelURL, !shut else { throw .notLoaded }
        defer { releaseWhenIdle() }
        let heard = try readyToRun(modelURL).runTimed(samples, language: language, vocabulary: vocabulary)
        return heard.corrected(for: SpeechWordLag.of(SpeechModelCatalog.model(atPath: modelURL.path)))
    }

    /// The model with no stream open on its session, which is when it runs; a stream ended here feeds nothing more.
    private func readyToRun(_ url: URL) throws(SpeechEngineError) -> any LoadedModel {
        let model = try reopen(url)
        if stream != nil {
            model.resetStream()
            stream = nil
        }
        return model
    }

    public func unload() {
        idleTask?.cancel()
        idleTask = nil
        stream = nil
        model = nil
        modelURL = nil
    }

    /// The model, opened again if the idle release dropped it.
    func reopen(_ url: URL) throws(SpeechEngineError) -> any LoadedModel {
        if let model { return model }
        // Exiting: a stream must not bring a model back while `exit` runs.
        guard !shut else { throw .notLoaded }
        let opened = try open(url)
        model = opened
        return opened
    }

    /// Frees the model before the process exits, after any run in progress. ggml keeps its Metal devices in a
    /// static list whose destructor, run by `exit`, aborts while a buffer of a loaded model is still alive; the
    /// engine may hold one for `IdleRelease.after` past its last use. Blocks the caller up to `limit`, so never call
    /// it from the engine's own queue. False when a run still holds the queue at the limit: the model is then still
    /// loaded and the caller decides how to exit.
    public nonisolated func shutDown(within limit: Duration = .seconds(5)) -> Bool {
        let done = DispatchSemaphore(value: 0)
        queue.async { [self] in
            assumeIsolated { $0.close() }
            done.signal()
        }
        let (seconds, attoseconds) = limit.components
        let nanoseconds = Int(seconds) * 1_000_000_000 + Int(attoseconds / 1_000_000_000)
        return done.wait(timeout: .now() + .nanoseconds(nanoseconds)) == .success
    }

    private func close() {
        unload()
        shut = true
    }

    func releaseWhenIdle() {
        idleTask?.cancel()
        uses += 1
        let use = uses, idleRelease = idleRelease
        idleTask = Task { [weak self] in
            await idleRelease.sleep(idleRelease.after)
            await self?.release(after: use)
        }
    }

    private func release(after use: Int) {
        // An open stream needs the model's session; each of its feeds starts the idle time again.
        guard use == uses, !Task.isCancelled, stream == nil else { return }
        model = nil
        idleTask = nil
    }
}
