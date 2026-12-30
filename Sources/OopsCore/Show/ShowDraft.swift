import Foundation

/// A walkthrough being recorded or written. No cleanup touches it while this lives; if Oops goes away first, it becomes
/// one of `ShowStore.interrupted`.
public final class ShowDraft: Sendable {
    public let id: String
    private let store: ShowStore
    private let directory: ShowDirectory

    init(id: String, store: ShowStore, directory: ShowDirectory) { self.id = id; self.store = store; self.directory = directory }

    /// Where its files go until it is published. They move with it.
    public var folder: URL { store.root.appending(path: "\(ShowStore.staging)/\(id)", directoryHint: .isDirectory) }

    /// Makes it a finished walkthrough, in one step, and lets go of it. Every file the session lists has to be there,
    /// written and closed. Its `timeline.json` is written here, last, so one found after a crash means that only this step
    /// was missing.
    @discardableResult public func publish(_ session: ShowSession) throws -> URL {
        guard session.id == id else { throw ShowStoreError.wrongSession }
        try directory.prepare(for: session)
        try directory.write(session.encoded(), to: ShowStore.timeline)
        try store.publish(id, directory)
        directory.unlock()
        return store.url(of: id)
    }

    /// Deletes everything recorded.
    public func discard() throws {
        guard let staging = try store.open()?.directory(ShowStore.staging), try staging.contains(directory, as: id) else { throw ShowStoreError.notFound }
        var bytes = 0
        try store.discard(id, from: staging, reclaimed: &bytes)
    }
}

/// Holds a finished walkthrough for reading. Nothing is removed from it until this is released or gone.
public final class ShowClaim: Sendable {
    public let folder: URL
    private let directory: ShowDirectory

    init(folder: URL, directory: ShowDirectory) { self.folder = folder; self.directory = directory }

    public func release() { directory.unlock() }
}

extension ShowStore {
    /// Moves a complete draft, held alone, among the finished walkthroughs.
    func publish(_ id: String, _ draft: ShowDirectory) throws {
        guard let folder = try open(), let staging = try folder.directory(Self.staging), try staging.contains(draft, as: id) else {
            throw ShowStoreError.notFound
        }
        guard try folder.info(id) == nil else { throw ShowStoreError.alreadyExists }
        try staging.move(id, to: folder, as: id)
    }
}

extension ShowDirectory {
    /// Makes sure that this can become a finished walkthrough: only plain files, their owner's alone, and every one that
    /// `session` lists.
    func prepare(for session: ShowSession) throws {
        try makePrivate()
        let missing = try session.files.filter { try file($0.rawValue) == nil }
        guard missing.isEmpty else { throw ShowStoreError.missingFiles(missing) }
    }
}
