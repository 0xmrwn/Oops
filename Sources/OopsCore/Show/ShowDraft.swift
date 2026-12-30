import Foundation
import Synchronization

/// A walkthrough being recorded or written. No cleanup touches it while this lives; if Oops goes away first, it becomes
/// one of `ShowStore.interrupted`.
public final class ShowDraft: Sendable {
    public let id: String
    private let store: ShowStore
    private let directory: ShowDirectory
    /// One of publish and discard at a time. Whichever comes first is the last.
    private let ending = Mutex(())

    init(id: String, store: ShowStore, directory: ShowDirectory) { self.id = id; self.store = store; self.directory = directory }

    /// Where its files go until it is published. They move with it.
    public var folder: URL { store.root.appending(path: "\(ShowStore.staging)/\(id)", directoryHint: .isDirectory) }

    /// Makes it a finished walkthrough, in one step, and lets go of it. Every file the session lists has to be there,
    /// written and closed. Its `timeline.json` is written here, last, so one found after a crash means that only this step
    /// was missing.
    @discardableResult public func publish(_ session: ShowSession) throws -> URL {
        guard session.id == id else { throw ShowStoreError.wrongSession }
        return try ending.withLock { _ in
            // Before anything is written: once published, this folder is the finished walkthrough's.
            _ = try stagingFolder()
            try directory.prepare(for: session)
            try directory.write(session.encoded(), to: ShowStore.timeline)
            try store.publish(id, directory)
            directory.unlock()
            return store.url(of: id)
        }
    }

    /// Deletes everything recorded.
    public func discard() throws {
        try ending.withLock { _ in
            var bytes = 0
            try store.discard(id, from: stagingFolder(), reclaimed: &bytes)
        }
    }

    /// The folder of drafts, while this is one of them.
    private func stagingFolder() throws -> ShowDirectory {
        guard let staging = try store.open()?.directory(ShowStore.staging), try staging.contains(directory, as: id) else { throw ShowStoreError.notFound }
        return staging
    }
}

/// Holds a finished walkthrough for reading. Nothing is removed from it until this is released or gone.
public final class ShowClaim: Sendable {
    public let folder: URL
    private let directory: ShowDirectory

    init(folder: URL, directory: ShowDirectory) { self.folder = folder; self.directory = directory }

    public func release() { directory.unlock() }

    var session: ShowSession { get throws { try directory.session(named: folder.lastPathComponent) } }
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
    /// `session` lists, with a recording that a cleanup can tell from the rest even when the session no longer names it.
    func prepare(for session: ShowSession) throws {
        if let recording = session.artifacts.first(where: { $0.kind == .recording })?.file?.rawValue {
            guard ShowSession.isMedia(recording), session.media(among: [recording]) == [recording] else { throw ShowStoreError.unknownRecording }
        }
        try makePrivate()
        let missing = try session.files.filter { try file($0.rawValue) == nil }
        guard missing.isEmpty else { throw ShowStoreError.missingFiles(missing) }
    }
}
