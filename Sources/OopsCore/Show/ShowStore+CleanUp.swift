import Foundation

// What goes and when, after the retention of Hex's annotation packages (github.com/anomalyco/hex,
// `crates/capture/src/retention.rs` at c9dc162; MIT, Copyright (c) 2026 Christopher Langton): the heavy media first and
// the package later, never one that is pinned or claimed, checked again once it is held. It differs where the store does.
// Claims are locks that a crash releases, where Hex's live in the process and its markers on disk go stale after a day;
// the media is deleted rather than sent to the Trash, since the promise is that it is gone; there is a limit in bytes;
// and a package that can't be read still expires, by its folder's date, because this folder is nobody else's.

public extension ShowStore {
    /// Removes what is past its time, then the oldest of what is left while it takes more than the limit, or while the
    /// disk has less than `bytes` to spare: videos first, whole walkthroughs next. Kept walkthroughs, those in use and the
    /// latest one are never removed to make room. Doing it again changes nothing.
    @discardableResult func cleanUp(needing bytes: Int = 0) throws -> ShowCleanup {
        guard let folder = try open() else {
            return ShowCleanup(shortfallBytes: max(0, bytes - (freeSpace(root.deletingLastPathComponent()) ?? bytes)))
        }
        // One cleanup at a time: two would each make the same room, out of different walkthroughs.
        guard try folder.lock(.exclusive, patience: .seconds(5)) else { throw ShowStoreError.inUse }
        defer { folder.unlock() }
        var pass = ShowCleanupPass(store: self, folder: folder, retention: retention, now: clock())
        // Asked before anything is deleted: the system can take a while to count what was.
        pass.needed = max(0, bytes - (freeSpace(root) ?? bytes))
        return pass.run()
    }
}

/// One cleanup, with the store's folder locked.
struct ShowCleanupPass {
    /// Something that can go, as found before it is held.
    struct Item {
        let name: String
        /// Its folder, which another by the same name isn't: only this one's age is known.
        let folder: stat.Identity
        /// Finished, or else an interrupted recording, which is all media.
        let isFinished: Bool
        let recordedMs: Int
        var bytes: Int
        var hasMedia: Bool
        /// The media is due whatever its age: a cleanup stopped halfway through it, or its file is already gone or empty.
        var isHalfExpired = false
        var isInUse = false
    }

    let store: ShowStore
    let folder: ShowDirectory
    let retention: ShowRetention
    let now: Int
    /// The room still to make on the disk.
    var needed = 0
    private var items: [Item] = []
    private var result = ShowCleanup()

    init(store: ShowStore, folder: ShowDirectory, retention: ShowRetention, now: Int) {
        self.store = store; self.folder = folder; self.retention = retention; self.now = now
    }

    mutating func run() -> ShowCleanup {
        let needed = needed
        attempt { try $0.emptyTrash() }
        attempt { try $0.recover() }
        attempt { try $0.scan() }
        expire()
        makeRoom()
        result.overLimitBytes = max(0, automaticBytes - limit)
        result.shortfallBytes = max(0, needed - result.reclaimedBytes)
        return result
    }

    /// One walkthrough's trouble never stops the rest from being cleaned up.
    @discardableResult private mutating func attempt(_ step: (inout Self) throws -> Void) -> Bool {
        do { try step(&self); return true } catch {
            result.failures += 1
            return false
        }
    }

    /// What deletions left behind. One that is under way holds its folder and finishes by itself.
    private mutating func emptyTrash() throws {
        guard let trash = try folder.directory(ShowStore.trash) else { return }
        for name in try trash.names() {
            attempt { pass in
                let discarded = try trash.directory(name)
                guard try discarded?.lock(.exclusive, patience: .zero) != false else { return }
                try withExtendedLifetime(discarded) { try trash.remove(name, reclaimed: &pass.result.reclaimedBytes) }
            }
        }
    }

    // MARK: Finding

    /// Publishes the drafts that only lacked that.
    private mutating func recover() throws {
        guard let staging = try folder.directory(ShowStore.staging) else { return }
        for name in try staging.names() where ShowPath.isSafeName(name) {
            attempt { pass in
                guard let draft = try pass.hold(name, in: staging), try draft.info(ShowStore.timeline) != nil else { return }
                try draft.prepare(for: draft.session(named: name))
                try pass.store.publish(name, draft)
                pass.result.recovered.append(name)
            }
        }
    }

    private mutating func scan() throws {
        for name in try folder.names() where ShowPath.isSafeName(name) {
            attempt { pass in
                guard let directory = try pass.folder.directory(name), try directory.info(ShowStore.timeline) != nil else { return }
                let files = try directory.files(), bytes = files.reduce(0) { $0 + $1.bytes }
                if try directory.isKept { pass.result.keptBytes += bytes; return }
                do {
                    let session = try directory.session(named: name), media = session.media(among: files.map(\.path))
                    let recording = session.artifacts.first { $0.kind == .recording }
                    let isGone = recording?.file.map { file in !files.contains { $0.path == file.rawValue && $0.bytes > 0 } } ?? false
                    pass.items.append(Item(name: name, folder: try directory.info().identity, isFinished: true, recordedMs: try pass.date(directory, session.startedAtMs),
                                           bytes: bytes, hasMedia: !media.isEmpty,
                                           isHalfExpired: isGone || (recording?.status == .expired && !media.isEmpty)))
                } catch where error is ShowFormatError || [.wrongSession, .notFound].contains(error as? ShowStoreError) {
                    // Deleted while it was looked at.
                    guard try directory.info(ShowStore.timeline) != nil else { return }
                    // Another version's, or damaged: nothing in it can be updated, so it goes whole or not at all.
                    pass.items.append(Item(name: name, folder: try directory.info().identity, isFinished: true, recordedMs: try pass.date(directory),
                                           bytes: bytes, hasMedia: false))
                }
            }
        }
        if let staging = try folder.directory(ShowStore.staging) {
            for name in try staging.names() where ShowPath.isSafeName(name) {
                attempt { pass in
                    guard let draft = try staging.directory(name) else { return }
                    pass.items.append(Item(name: name, folder: try draft.info().identity, isFinished: false, recordedMs: try pass.date(draft),
                                           bytes: try draft.files().reduce(0) { $0 + $1.bytes }, hasMedia: true))
                }
            }
        }
        items.sort { ($0.recordedMs, $0.name) < ($1.recordedMs, $1.name) }
    }

    /// When a walkthrough was recorded, going by its folder's date if it can't say so itself. The clock can have been wrong then: one from the future would stay until that day,
    /// so it counts from the first cleanup that saw it, which its folder's date remembers.
    private func date(_ directory: ShowDirectory, _ startedAtMs: Int? = nil) throws -> Int {
        if try (startedAtMs ?? .max) > now && directory.info().modifiedMs > now { try directory.setModified(ms: now) }
        return try directory.recordedMs(startedAtMs, now: now)
    }

    /// What the limit is about: everything but the kept walkthroughs.
    private var automaticBytes: Int { items.reduce(0) { $0 + $1.bytes } }
    private var limit: Int { max(0, retention.maxBytes) }

    // MARK: Removing

    private mutating func expire() {
        for index in items.indices {
            let item = items[index]
            let age = now - item.recordedMs
            if age >= (item.isFinished ? retention.packageMs : retention.mediaMs) {
                remove(index)
            } else if item.isFinished, item.isHalfExpired || (item.hasMedia && age >= retention.mediaMs) {
                expireMedia(index)
            }
        }
    }

    private mutating func makeRoom() {
        // The latest walkthrough is the one just copied somewhere, so a limit too small for it doesn't take it at once;
        // the latest interrupted recording may be about to be resumed.
        let latest = [true, false].compactMap { finished in items.last { $0.isFinished == finished && $0.bytes > 0 }?.name }
        // One in use goes once it is let go. A newer one doesn't go in its place for the limit's sake.
        var over = automaticBytes - limit - items.reduce(0) { $0 + ($1.isInUse && $1.isFinished ? $1.bytes : 0) }
        needed = max(0, needed - result.reclaimedBytes)
        for mediaOnly in [true, false] {
            for index in items.indices where (over > 0 || needed > 0) && !latest.contains(items[index].name) {
                let item = items[index]
                if item.bytes == 0 || item.isInUse || (mediaOnly && !item.hasMedia) { continue }
                let reclaimed = result.reclaimedBytes
                if mediaOnly, item.isFinished { expireMedia(index) } else { remove(index) }
                needed -= result.reclaimedBytes - reclaimed
                over -= item.bytes - items[index].bytes
                if items[index].isInUse, item.isFinished { over -= item.bytes }
            }
        }
    }

    private mutating func remove(_ index: Int) {
        let item = items[index]
        attempt { pass in
            guard let parent = item.isFinished ? pass.folder : try pass.folder.directory(ShowStore.staging) else { return }
            // For a draft, not while another begins (`ShowStore.begin`).
            guard try item.isFinished || parent.lock(.exclusive, patience: .zero) else { pass.items[index].isInUse = true; return }
            defer { if !item.isFinished { parent.unlock() } }
            guard let held = try pass.hold(item, in: parent) else { pass.items[index].isInUse = true; return }
            if item.isFinished, try held.isKept { pass.noteKept(index); return }
            try withExtendedLifetime(held) { try pass.store.discard(item.name, from: parent, reclaimed: &pass.result.reclaimedBytes) }
            pass.items[index].bytes = 0
            pass.result.removed.append(item.name)
        }
    }

    /// Kept since it was found, so none of it counts towards the limit anymore.
    private mutating func noteKept(_ index: Int) {
        result.keptBytes += items[index].bytes
        items[index].bytes = 0
    }

    /// Deletes the video and any raw audio, last: first the timeline says that they are gone and the documents stop
    /// linking to them, so a crash on the way leaves files too many, which the next cleanup finds, and never a dead link.
    private mutating func expireMedia(_ index: Int) {
        let item = items[index]
        attempt { pass in
            guard let held = try pass.hold(item, in: pass.folder) else { pass.items[index].isInUse = true; return }
            if try held.isKept { pass.noteKept(index); return }
            var session = try held.session(named: item.name)
            let media = session.media(among: try held.files().map(\.path))
            session.expireRecording()
            func update() throws {
                try held.write(session.encoded(), to: ShowStore.timeline)
                for (path, content) in try pass.store.documents(session) { try held.write(content, to: path.rawValue) }
            }
            func erase() throws { for path in media { try held.remove(path, reclaimed: &pass.result.reclaimedBytes) } }
            // Counted again, since the rewritten files can have grown or shrunk.
            defer { if let files = try? held.files() { pass.items[index].bytes = files.reduce(0) { $0 + $1.bytes } } }
            do { try update() } catch let error as POSIXError where [.ENOSPC, .EDQUOT].contains(error.code) {
                // The disk is too full to say so first, and the video is what fills it. Its empty file stays until it is
                // said, so that the next cleanup knows if this one can't.
                for path in media { try held.empty(path, reclaimed: &pass.result.reclaimedBytes) }
                try update()
            }
            try erase()
            // All this writing dated the folder today, and its date can be the only one it has.
            try held.setModified(ms: item.recordedMs)
            pass.items[index].hasMedia = false
            pass.result.expired.append(item.name)
        }
    }

    /// The folder that was found as `item`, held alone; nil when it is in use, or gone, even if another took its name.
    private func hold(_ item: Item, in parent: ShowDirectory) throws -> ShowDirectory? {
        guard let held = try hold(item.name, in: parent), try held.info().identity == item.folder else { return nil }
        // Some disks give a new folder the number of one just deleted, so its date has to be the same too.
        let startedAtMs = item.isFinished ? (try? held.session(named: item.name))?.startedAtMs : nil
        return try date(held, startedAtMs) == item.recordedMs ? held : nil
    }

    private func hold(_ name: String, in parent: ShowDirectory) throws -> ShowDirectory? {
        do { return try ShowStore.hold(name, in: parent, .exclusive, patience: .zero) } catch let error as ShowStoreError
            where [.inUse, .notFound].contains(error) { return nil }
    }
}

extension ShowDirectory {
    /// When the walkthrough in this folder was recorded, never later than `now`: its folder's date where it says nothing
    /// or a day to come.
    func recordedMs(_ startedAtMs: Int?, now: Int) throws -> Int {
        if let startedAtMs, startedAtMs <= now { return max(0, startedAtMs) }
        return min(try info().modifiedMs, now)
    }
}

extension ShowSession {
    /// Those of `files` that a video's time limit is about: the recording, and any other video or audio, listed or not,
    /// finished or not (`audio.wav.partial`).
    func media(among files: [String]) -> [String] {
        let recording = artifacts.first { $0.kind == .recording }?.file?.rawValue
        let others = Set((artifacts.filter { $0.kind != .recording }.compactMap(\.file) + frames.flatMap { [$0.file, $0.cleanFile, $0.detail?.file].compactMap(\.self) })
            .map { $0.rawValue.lowercased() } + [ShowStore.timeline])
        return files.filter { ($0 == recording || Self.isMedia($0)) && !others.contains($0.lowercased()) }
    }

    /// Whether `path` is named as a video or audio file.
    static func isMedia(_ path: String) -> Bool {
        var parts = path.lowercased().split(separator: ".")
        if parts.last == "partial" { parts.removeLast() }
        return parts.count > 1 && ["mp4", "mov", "m4v", "m4a", "aac", "caf", "wav"].contains(parts.last)
    }

    /// The same walkthrough once its recording was removed.
    mutating func expireRecording() {
        artifacts = artifacts.map { $0.kind == .recording && $0.status == .available ? ShowArtifact(kind: .recording, status: .expired, startsAtMs: $0.startsAtMs) : $0 }
    }
}
