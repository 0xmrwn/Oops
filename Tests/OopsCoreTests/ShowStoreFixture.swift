import Foundation
@testable import OopsCore
import Synchronization
import Testing

/// A walkthrough store in a temporary folder, at a time the test sets, holding synthetic walkthroughs: the files are
/// filler of known sizes, and nothing in them was recorded.
final class ShowStoreFixture: Sendable {
    final class Box<Value: Sendable>: Sendable {
        private let mutex: Mutex<Value>
        init(_ value: Value) { mutex = Mutex(value) }
        var value: Value { get { mutex.withLock { $0 } } set { mutex.withLock { $0 = newValue } } }
        func update(_ change: @Sendable (inout Value) -> Void) { mutex.withLock { change(&$0) } }
    }

    static let hour = 3_600_000, day = 24 * hour
    static let videoBytes = 200_000, audioBytes = 50_000
    /// When the tests' walkthroughs are recorded, give or take: now, because the folders they make are dated by the system.
    static let start = ShowStore.now() / 1_000 * 1_000

    /// Holds `Show`, the store, and `outside`, which nothing may touch.
    let base: URL
    let now = Box(ShowStoreFixture.start)
    let freeSpace = Box<Int?>(nil)
    /// Runs the next time the documents are written, which is halfway through a cleanup.
    let onDocuments = Box<(@Sendable () throws -> Void)?>(nil)
    /// How long the store waits for a walkthrough: short where a test expects it to be in use.
    let patience: Duration
    let store: ShowStore

    var root: URL { base.appending(path: "Show") }
    var outside: URL { base.appending(path: "outside") }

    init(_ retention: ShowRetention = ShowRetention(), patience: Duration = .milliseconds(50)) throws {
        self.patience = patience
        base = FileManager.default.temporaryDirectory.appending(path: "ShowStore-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: base.appending(path: "outside"), withIntermediateDirectories: true)
        try Data("not yours".utf8).write(to: base.appending(path: "outside/recording.mp4"))
        store = Self.open(base, retention, patience, now, freeSpace, onDocuments)
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    /// Runs `body` on a new fixture, then checks that it left what is outside the store alone.
    static func run(_ retention: ShowRetention = ShowRetention(), _ body: (ShowStoreFixture) throws -> Void) throws {
        let fixture = try ShowStoreFixture(retention)
        try body(fixture)
        #expect(try String(contentsOf: fixture.outside.appending(path: "recording.mp4"), encoding: .utf8) == "not yours")
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.outside.path) == ["recording.mp4"])
    }

    /// The same folder as another launch of Oops, or another copy of it, sees it.
    func relaunched() -> ShowStore { Self.open(base, store.retention, patience, now, freeSpace, onDocuments) }

    private static func open(_ base: URL, _ retention: ShowRetention, _ patience: Duration, _ now: Box<Int>, _ freeSpace: Box<Int?>,
                             _ onDocuments: Box<(@Sendable () throws -> Void)?>) -> ShowStore {
        ShowStore(root: base.appending(path: "Show", directoryHint: .isDirectory), retention: retention, patience: patience, clock: { now.value }, freeSpace: { _ in freeSpace.value }, documents: { session in
            let step = onDocuments.value
            onDocuments.value = nil
            try step?()
            return documents(session)
        })
    }

    // MARK: Walkthroughs

    /// The canonical walkthrough, recorded `hours` after `start`.
    static func session(_ id: String, hours: Int = 0) -> ShowSession {
        let take = ShowFixtures.runs().session()
        return ShowSession(id: id, startedAtMs: start + hours * hour, durationMs: take.durationMs, display: take.display, speech: take.speech,
                           transcript: take.transcript, marks: take.marks, pointer: take.pointer, frames: take.frames, artifacts: take.artifacts)
    }

    /// What a finished package's documents say of the recording: a link while there is one.
    static func documents(_ session: ShowSession) -> [ShowPath: Data] {
        let recording = session.artifacts.first { $0.kind == .recording }
        let line = recording?.file.map { "Watch the [video](\($0.rawValue))." } ?? "The video is gone."
        return [.fixture("README.md"): Data("# Walkthrough\n\n\(line)\n".utf8), .fixture("transcript.md"): Data("\(session.transcript?.text ?? "")\n\n\(line)\n".utf8)]
    }

    /// Everything `session` lists, and the raw audio, which it doesn't.
    static func fill(_ folder: URL, for session: ShowSession) throws {
        for file in session.files {
            let url = file.url(in: folder)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 7, count: file.rawValue == "recording.mp4" ? videoBytes : 1_000).write(to: url)
        }
        for (path, content) in documents(session) { try content.write(to: path.url(in: folder)) }
        try Data(repeating: 7, count: audioBytes).write(to: folder.appending(path: "audio.wav.partial"))
    }

    /// Records and publishes a walkthrough.
    @discardableResult func add(_ id: String, hours: Int = 0) throws -> URL {
        let draft = try store.begin(id: id), session = Self.session(id, hours: hours)
        try Self.fill(draft.folder, for: session)
        return try draft.publish(session)
    }

    // MARK: Looking

    func ids() throws -> [String] { try store.sessions().map(\.id) }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root.appending(path: path).path) }

    /// The size of every file in the store, hidden ones included, counted apart from the store.
    func bytesOnDisk() throws -> Int {
        try FileManager.default.subpathsOfDirectory(atPath: root.path).reduce(0) { total, path in
            let attributes = try FileManager.default.attributesOfItem(atPath: root.appending(path: path).path)
            return total + (attributes[.type] as? FileAttributeType == .typeRegular ? (attributes[.size] as? Int ?? 0) : 0)
        }
    }

    /// Whether a walkthrough says about its video what is true: listed and linked while it is there, neither once it isn't.
    func isTruthful(_ id: String) throws -> Bool {
        let folder = root.appending(path: id), session = try ShowSession(json: Data(contentsOf: folder.appending(path: "timeline.json")))
        let isThere = exists("\(id)/recording.mp4"), recording = session.artifacts.first { $0.kind == .recording }
        let links = try ["README.md", "transcript.md"].map { try String(contentsOf: folder.appending(path: $0), encoding: .utf8).contains("](recording.mp4)") }
        return recording?.status == (isThere ? .available : .expired) && links == [isThere, isThere] && session.missingFiles(in: folder).isEmpty
    }

    func setModified(_ path: String, hours: Int) throws {
        let date = Date(timeIntervalSince1970: Double(Self.start / 1_000 + hours * 3_600))
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: root.appending(path: path).path)
    }
}
