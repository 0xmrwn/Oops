import AppKit
@testable import Oops
@testable import OopsCore
import Testing

/// From the first picture to a published folder, with a drawn display, a generated voice and a made-up transcript.
@Suite(.oneRecordingAtATime) @MainActor struct ShowWalkthroughTests {
    private let base = FileManager.default.temporaryDirectory.appending(path: "show-walkthrough-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let screen = FakeScreen(), voice = FakeVoice()
    private let target = ShowTarget(id: 1, name: "Display", display: ShowDisplay(
        bounds: ShowRect(x: 0, y: 0, width: 640, height: 360), pixelWidth: 640, pixelHeight: 360
    ))
    private var root: URL { base.appending(path: "Show") }
    /// Said in the last moments of the voice: how long before the first picture it starts depends on the machine.
    private func words(in samples: [Float]) -> SpeechTranscription {
        let endMs = samples.count / 16
        return SpeechTranscription(text: "Move this next to that.", words: [("Move", 600), ("this", 500), ("next", 400), ("to", 300), ("that.", 200)].compactMap {
            SpeechSpan(text: $0.0, startMs: endMs - $0.1, endMs: endMs - $0.1 + 80)
        })
    }

    private func store(freeSpace: Int? = nil) -> ShowStore { ShowStore(root: root, freeSpace: { _ in freeSpace }, documents: ShowDocuments.write) }

    private func walkthrough(in store: ShowStore, transcribe: @escaping ShowWalkthrough.Transcribe) -> ShowWalkthrough {
        ShowWalkthrough(store: store, transcribe: transcribe) { [screen, voice] in
            ShowRecorder(folder: $0, screen: screen, source: voice, pointer: ShowPointerRecorder { CGPoint(x: 320, y: 90) })
        }
    }

    /// Records for a moment, with `marks`, and gives what it lacks.
    private func record(_ walkthrough: ShowWalkthrough, marks: Int = 2) async throws -> ShowShortfall? {
        try await walkthrough.start(on: target) { _ in Issue.record("ended by itself") }
        for number in 0..<marks { try await Task.sleep(for: .milliseconds(250)); walkthrough.mark(number + 1) }
        try await Task.sleep(for: .milliseconds(300))
        let finished = try await walkthrough.finish()
        #expect(finished.id == walkthrough.session?.id)
        #expect(try store().handoff(finished.id) == finished.handoff)
        return finished.shortfall
    }

    /// Everything the folder has is private, listed and linked from its documents, and nothing is linked that isn't there.
    private func expectWhole(_ folder: URL) throws -> ShowSession {
        let session = try ShowSession(json: Data(contentsOf: folder.appending(path: "timeline.json")))
        #expect(session.missingFiles(in: folder).isEmpty)
        let present = try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.contains(".") }
        let expected = Set(session.files.map(\.rawValue) + ["timeline.json"])
        #expect(expected.symmetricDifference(present).isEmpty, "\(expected.symmetricDifference(present))")
        var linked: Set<String> = []
        for document in present where document.hasSuffix(".md") {
            let text = try String(contentsOf: folder.appending(path: document), encoding: .utf8)
            #expect(!text.contains(base.path) && !text.contains(NSUserName()))
            for link in text.matches(of: #/\]\(([^)]*)\)/#).map({ String($0.output.1) }) {
                #expect(FileManager.default.fileExists(atPath: folder.appending(path: link).path), "\(document) links to \(link)")
                linked.insert(link)
            }
        }
        let unlinked = Set(present).subtracting(linked).subtracting(["README.md", "timeline.json"])
        #expect(unlinked.isEmpty, "\(unlinked)")
        return session
    }

    /// The one folder being written.
    private static func draft(in root: URL) -> String? {
        try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: ".staging").path).first
    }

    private func expectNothingLeft(_ store: ShowStore) throws {
        #expect(try store.sessions().isEmpty && store.interrupted().isEmpty)
        let files = (try? FileManager.default.subpathsOfDirectory(atPath: root.path))?.filter { $0.contains("recording") || $0.hasSuffix(".jpg") || $0.hasSuffix(".md") }
        #expect(files?.isEmpty != false, "\(files ?? [])")
    }

    @Test func `a walkthrough is published whole and reads the same wherever it is moved`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = store()
        var heard = 0
        let walkthrough = walkthrough(in: store) { heard = $0.count; return words(in: $0) }
        #expect(try await record(walkthrough) == nil)
        #expect(heard > 8_000, "the model is given the voice")
        #expect(try store.interrupted().isEmpty)
        let id = try #require(try store.sessions().first?.id)
        #expect(id == walkthrough.session?.id)
        let handoff = try #require(try store.handoff(id)), path = try #require(handoff.firstMatch(of: #/`([^`]+)`/#)?.output.1)
        #expect(path.hasPrefix("/") && FileManager.default.contents(atPath: String(path))?.starts(with: Data("# Walkthrough".utf8)) == true)
        #expect(handoff.contains("with 2 marked moments.") && !handoff.contains("Move this"), "it repeats nothing that was said")
        let moved = base.appending(path: "À partager – été ✨/copie n° 2")
        try FileManager.default.createDirectory(at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: root.appending(path: id), to: moved)

        let session = try expectWhole(moved)
        #expect(session.speech == .transcribed && session.transcript?.timing == .words && session.marks.map(\.number) == [1, 2])
        #expect(session.frames.map(\.detail?.file.rawValue) == ["details/mark-1.png", "details/mark-2.png"])
        let transcript = try String(contentsOf: moved.appending(path: "transcript.md"), encoding: .utf8)
        #expect(transcript.contains(" [1]") && transcript.contains(" [2]") && !transcript.contains("## Marks"))
        #expect(transcript.replacing(#/ ?\[\d\]/#, with: "").contains("> Move this next to that.\n"))
        let overview = try #require(NSImage(contentsOf: moved.appending(path: "overview.jpg"))?.representations.first)
        #expect(max(overview.pixelsWide, overview.pixelsHigh) <= 2_000 && overview.pixelsWide > 640)
    }

    @Test func `without a model it is ready and says that the transcript is missing`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = store()
        #expect(try await record(walkthrough(in: store) { _ in nil }) == .transcript)
        #expect(try await record(walkthrough(in: store) { _ in throw SpeechEngineError.notLoaded }) == .transcript)
        for stored in try store.sessions() {
            let session = try expectWhole(root.appending(path: stored.id))
            #expect(session.speech == .unavailable && session.artifacts.first { $0.kind == .transcript }?.status == .failed)
        }
        #expect(try store.sessions().count == 2)
    }

    @Test func `nobody marked or said anything: pictures at regular moments stand for it`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = store(), walkthrough = walkthrough(in: store) { _ in SpeechTranscription(text: " \n") }
        #expect(try await record(walkthrough, marks: 0) == nil)
        let session = try expectWhole(root.appending(path: #require(walkthrough.session?.id)))
        #expect(session.speech == .silent && session.marks.isEmpty)
        #expect(session.frames.map(\.file.rawValue) == ["frames/moment-1.jpg", "frames/moment-2.jpg"])
        #expect(session.frames.allSatisfy { $0.mark == nil && abs($0.capturedMs - $0.requestedMs) <= 100 })
    }

    @Test func `a picture that went missing is neither listed nor linked`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = store(), walkthrough = walkthrough(in: store) { [root] samples in
            let draft = root.appending(path: ".staging/\(try #require(Self.draft(in: root)))")
            try FileManager.default.removeItem(at: draft.appending(path: "frames/mark-1.jpg"))
            try FileManager.default.removeItem(at: draft.appending(path: "details/mark-2.png"))
            // What is left of the first mark's pictures is listed nowhere.
            for file in ["frames/mark-1-clean.jpg", "details/mark-1.png"] { try FileManager.default.removeItem(at: draft.appending(path: file)) }
            return words(in: samples)
        }
        #expect(try await record(walkthrough) == .pictures)
        let session = try expectWhole(root.appending(path: #require(walkthrough.session?.id)))
        #expect(session.frames.map(\.mark) == [2] && session.frames.first?.detail == nil)
    }

    @Test func `one that can't be published leaves nothing that looks finished`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = store(), walkthrough = walkthrough(in: store) { [root] _ in
            try FileManager.default.removeItem(at: root.appending(path: ".staging/\(try #require(Self.draft(in: root)))/recording.mp4"))
            return nil
        }
        await #expect(throws: ShowFailure.saving) { try await record(walkthrough) }
        #expect(try store.sessions().isEmpty && walkthrough.session == nil)
        walkthrough.cancel()
        try expectNothingLeft(store)
    }

    @Test func `one discarded while its words are written is never published`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = store()
        var discard: (() -> Void)?
        let walkthrough = walkthrough(in: store) { discard?(); return words(in: $0) }
        discard = { walkthrough.cancel() }
        await #expect(throws: ShowFailure.saving) { try await record(walkthrough) }
        #expect(walkthrough.session == nil)
        try expectNothingLeft(store)
    }

    @Test func `one discarded in the instant it was published is gone at once, since Oops may be quitting`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = store()
        var discard: (() -> Void)?, wasPublished = false
        let walkthrough = walkthrough(in: store) {
            // Runs while the folder is published, and keeps the main thread from hearing that it was.
            Task { discard?() }
            return words(in: $0)
        }
        discard = {
            let deadline = ContinuousClock.now + .seconds(20)
            while !wasPublished, ContinuousClock.now < deadline { wasPublished = (try? store.sessions().isEmpty) == false }
            walkthrough.cancel()
            #expect((try? store.sessions().isEmpty) == true)
        }
        await #expect(throws: ShowFailure.saving) { try await record(walkthrough) }
        #expect(wasPublished && walkthrough.session == nil)
        try expectNothingLeft(store)
    }

    @Test func `a full disk refuses before anything is turned on`() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = store(freeSpace: 1_000), walkthrough = walkthrough(in: store) { _ in nil }
        await #expect(throws: ShowFailure.saving) { try await walkthrough.start(on: target) { _ in } }
        #expect(screen.starts == 0 && voice.opens == 0)
        try expectNothingLeft(store)
    }
}
