import Foundation
import Synchronization

public enum ShowStoreError: Error, Equatable {
    /// No walkthrough by that ID, or not anymore.
    case notFound
    /// Being recorded, read, exported or cleaned up.
    case inUse
    case alreadyExists
    /// The session isn't the draft's.
    case wrongSession
    /// The session lists files that its folder doesn't hold.
    case missingFiles([ShowPath])
    /// The session's recording isn't named as a video or audio file (`ShowSession.isMedia`), or is also listed as something else.
    case unknownRecording
    /// A link, a file that has another name elsewhere, or something that is neither a file nor a folder, where a
    /// walkthrough's file should be.
    case unsafeFile
    /// Exporting into the store itself, which would then clean the copy up.
    case insideStore
}

/// A walkthrough in the store.
public struct ShowStoredSession: Equatable, Identifiable, Sendable {
    public let session: ShowSession
    public let folder: URL
    /// Left alone by every cleanup until it isn't kept anymore.
    public let isKept: Bool
    public let bytes: Int
    /// What its age counts from, for a cleanup and for what is said of it.
    public let recordedMs: Int

    public var id: String { session.id }
}

/// The recorded walkthroughs, one owner-only folder each, apart from everything Dictate keeps. Inside `root`:
///
///     .staging/<id>/   being recorded or written, or left so by a crash
///     .trash/          on its way out; always there, since a full disk has no room for a new folder
///     <id>/            a finished walkthrough: it appears whole, by a rename, and leaves the same way
///     <id>/.keep       there while the walkthrough is kept
///
/// Names that start with a dot can't be a walkthrough's or one of its files' (`ShowPath`). Anything else in `root`, such
/// as a loose file, a link or a folder without a `timeline.json`, isn't the store's and is left alone.
///
/// Whoever works on a walkthrough holds a lock on its folder: alone to write or remove it, with others to read it. What
/// was decided before the lock is checked again under it. All of it is safe from any thread, and beside another copy of
/// Oops on the same folder. Nothing here logs what a walkthrough holds.
public final class ShowStore: Sendable {
    static let timeline = "timeline.json"
    static let keepMark = ".keep"
    static let staging = ".staging"
    static let trash = ".trash"

    public let root: URL
    private let policy: Mutex<ShowRetention>
    private let patience: Duration
    let clock: @Sendable () -> Int
    let freeSpace: @Sendable (URL) -> Int?
    let documents: @Sendable (ShowSession) throws -> [ShowPath: Data]

    /// `documents` writes the files that speak of the others (`README.md`, `transcript.md`) from the session alone. It is
    /// called again when a video expires, so that nothing links to it anymore. `patience` is how long to wait for a
    /// walkthrough before it is `inUse`: a cleanup holds one for a moment, and the person waiting shouldn't notice.
    public init(root: URL, retention: ShowRetention = ShowRetention(), patience: Duration = .milliseconds(500), clock: @escaping @Sendable () -> Int = ShowStore.now,
                freeSpace: @escaping @Sendable (URL) -> Int? = ShowStore.freeSpace,
                documents: @escaping @Sendable (ShowSession) throws -> [ShowPath: Data]) {
        // Without the slash a folder's URL can end with: it would have a link in the store's place followed.
        var path = root.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        self.root = URL(filePath: path, directoryHint: .notDirectory)
        self.patience = patience; self.clock = clock; self.freeSpace = freeSpace; self.documents = documents
        policy = Mutex(retention)
    }

    /// Wall clock, in milliseconds since 1970, as `ShowSession.startedAtMs`.
    public static func now() -> Int { Int(Date().timeIntervalSince1970 * 1_000) }

    /// What the system can make available to something the person asked for.
    public static func freeSpace(at url: URL) -> Int? {
        // A URL remembers what it was asked before.
        var url = url
        url.removeAllCachedResourceValues()
        let bytes = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        return bytes.map { Int(clamping: $0) }
    }

    /// Applies from the next cleanup.
    public var retention: ShowRetention {
        get { policy.withLock { $0 } }
        set { policy.withLock { $0 = newValue } }
    }

    // MARK: Recording

    /// Starts a walkthrough: a private folder to record and write into, out of sight until it is published.
    public func begin(id: String = UUID().uuidString.lowercased()) throws -> ShowDraft {
        guard ShowPath.isSafeName(id) else { throw ShowStoreError.unsafeFile }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let folder = try ShowDirectory(root)
        for name in [Self.staging, Self.trash] { try folder.makeDirectory(name) }
        guard let staging = try folder.directory(Self.staging) else { throw ShowStoreError.unsafeFile }
        // Between being made and being held, a new folder looks like one a crash left: no cleanup removes any until this ends.
        guard try staging.lock(.shared, patience: patience) else { throw ShowStoreError.inUse }
        defer { staging.unlock() }
        guard try folder.info(id) == nil, try staging.info(id) == nil else { throw ShowStoreError.alreadyExists }
        try staging.makeDirectory(id)
        return ShowDraft(id: id, store: self, directory: try Self.hold(id, in: staging, .exclusive, patience: patience))
    }

    /// Recordings that something interrupted before they were published: `resume` one to save what it has or discard it.
    /// Left alone, they go when a video would.
    public func interrupted() throws -> [String] {
        guard let staging = try open()?.directory(Self.staging) else { return [] }
        return try staging.names().filter { name in
            guard ShowPath.isSafeName(name), let draft = try staging.directory(name) else { return false }
            // Long enough for a cleanup that is only looking at it.
            return try draft.lock(.shared, patience: .milliseconds(50))
        }
    }

    public func resume(_ id: String) throws -> ShowDraft {
        guard let staging = try open()?.directory(Self.staging) else { throw ShowStoreError.notFound }
        return ShowDraft(id: id, store: self, directory: try Self.hold(id, in: staging, .exclusive, patience: patience))
    }

    // MARK: Finished walkthroughs

    /// Newest first, each without the files someone took out of it. One whose file can't be read isn't listed, and still expires.
    public func sessions() throws -> [ShowStoredSession] {
        guard let folder = try open() else { return [] }
        let now = clock()
        return try folder.names().filter(ShowPath.isSafeName).compactMap { name -> ShowStoredSession? in
            guard let directory = try folder.directory(name), let session = try? directory.session(named: name) else { return nil }
            return ShowStoredSession(session: session.present(in: url(of: name)), folder: url(of: name), isKept: try directory.isKept,
                                     bytes: try directory.files().reduce(0) { $0 + $1.bytes }, recordedMs: try directory.recordedMs(session.startedAtMs, now: now))
        }.sorted { ($1.session.startedAtMs, $1.id) < ($0.session.startedAtMs, $0.id) }
    }

    /// Holds a walkthrough as it is, video included, for as long as the claim lives: nothing is removed from it meanwhile.
    public func claim(_ id: String) throws -> ShowClaim {
        ShowClaim(folder: url(of: id), directory: try hold(id, .shared))
    }

    /// Exempts a walkthrough from every cleanup, for good.
    public func keep(_ id: String) throws { try hold(id, .shared).mark(Self.keepMark) }

    /// The next cleanup treats it as any other: past its time, it goes then.
    public func unkeep(_ id: String) throws {
        var bytes = 0
        try hold(id, .shared).remove(Self.keepMark, reclaimed: &bytes)
    }

    /// Deletes a walkthrough now, kept or not, unless something is using it. Returns the bytes that freed.
    @discardableResult public func delete(_ id: String) throws -> Int {
        guard let folder = try open() else { throw ShowStoreError.notFound }
        let held = try hold(id, .exclusive)
        var bytes = 0
        try withExtendedLifetime(held) { try discard(id, from: folder, reclaimed: &bytes) }
        return bytes
    }

    /// Copies a walkthrough to a new folder at `destination`, complete or not at all: its timeline and the files it lists,
    /// without the store's own marks or any leftover. Returns the listed files that weren't there to copy.
    @discardableResult public func export(_ id: String, to destination: URL) throws -> [ShowPath] {
        let source = try hold(id, .shared)
        let parent = destination.deletingLastPathComponent()
        guard !Self.isPath(parent, inside: root) else { throw ShowStoreError.insideStore }
        guard try ShowDirectory(parent).info(destination.lastPathComponent) == nil else { throw ShowStoreError.alreadyExists }
        let partial = parent.appending(path: ".\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            let copy = try ShowDirectory(partial)
            var missing: [ShowPath] = [], copied: Set<ShowPath> = []
            for file in try source.session(named: id).files where copied.insert(file).inserted {
                if let content = try source.file(file.rawValue) { try copy.copy(content, to: file.rawValue) } else { missing.append(file) }
            }
            guard let timeline = try source.file(Self.timeline) else { throw ShowStoreError.notFound }
            try copy.copy(timeline, to: Self.timeline)
            guard rename(partial.path(percentEncoded: false), destination.path(percentEncoded: false)) == 0 else { throw ShowDirectory.error() }
            return missing
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
    }

    // MARK: Folders

    public func url(of id: String) -> URL { root.appending(path: id, directoryHint: .isDirectory) }

    /// The store's folder; nil when nothing was ever recorded. A link in its place is an error, not a store.
    func open() throws -> ShowDirectory? {
        do { return try ShowDirectory(root) } catch let error as POSIXError where error.code == .ENOENT { return nil }
    }

    private func hold(_ id: String, _ lock: ShowDirectory.Lock) throws -> ShowDirectory {
        guard let folder = try open() else { throw ShowStoreError.notFound }
        let held = try Self.hold(id, in: folder, lock, patience: patience)
        guard try held.info(Self.timeline) != nil else { throw ShowStoreError.notFound }
        return held
    }

    /// The folder `id`, locked, and still in its place once it is.
    static func hold(_ id: String, in folder: ShowDirectory, _ lock: ShowDirectory.Lock, patience: Duration) throws -> ShowDirectory {
        guard ShowPath.isSafeName(id), let held = try folder.directory(id) else { throw ShowStoreError.notFound }
        guard try held.lock(lock, patience: patience) else { throw ShowStoreError.inUse }
        guard try folder.contains(held, as: id) else { throw ShowStoreError.notFound }
        return held
    }

    /// Takes the folder `name`, which the caller holds alone until this returns, out of sight in one step, then deletes it.
    /// What a crash or an error leaves of it goes with the next cleanup.
    func discard(_ name: String, from folder: ShowDirectory, reclaimed: inout Int) throws {
        guard let root = try open() else { return }
        try root.makeDirectory(Self.trash)
        guard let trash = try root.directory(Self.trash) else { throw ShowStoreError.unsafeFile }
        let discarded = UUID().uuidString
        try folder.move(name, to: trash, as: discarded)
        try trash.remove(discarded, reclaimed: &reclaimed)
    }

    private static func isPath(_ url: URL, inside root: URL) -> Bool {
        func real(_ url: URL) -> [String]? {
            guard let path = realpath(url.path(percentEncoded: false), nil) else { return nil }
            defer { free(path) }
            return String(cString: path).split(separator: "/").map(String.init)
        }
        guard let path = real(url), let root = real(root) else { return false }
        return path.starts(with: root)
    }
}

extension ShowDirectory {
    /// The session in this folder, which has to be the one the folder is named after.
    func session(named name: String) throws -> ShowSession {
        guard let file = try file(ShowStore.timeline) else { throw ShowStoreError.notFound }
        // An empty file reads as nil, and is a damaged one.
        let session = try ShowSession(json: file.readToEnd() ?? Data())
        guard session.id == name else { throw ShowStoreError.wrongSession }
        return session
    }

    var isKept: Bool { get throws { try info(ShowStore.keepMark) != nil } }
}
