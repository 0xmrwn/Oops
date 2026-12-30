import Foundation

/// A folder of the walkthrough store, held open. Whatever is reached from it is opened one name at a time and never
/// through a symbolic link, so nothing the store reads, writes or deletes can be outside it, even when a path is swapped
/// for a link at the last moment. The store's locks are on these folders too (`flock`): two holders exclude each other in
/// one process or in two, and a crash lets go.
final class ShowDirectory: Sendable {
    enum Lock { case shared, exclusive }

    private let descriptor: Int32

    private init(descriptor: Int32) throws {
        guard descriptor >= 0 else { throw Self.error() }
        self.descriptor = descriptor
    }

    /// Links on the way to `url` are the system's business (`/tmp` is one). `url` itself can't be one, unless it ends with
    /// a slash, which asks for what it leads to.
    convenience init(_ url: URL) throws {
        try self.init(descriptor: open(url.path(percentEncoded: false), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
    }

    deinit {
        // Closing isn't enough: a process being launched at this moment has a copy of the descriptor, and so of the lock,
        // until it runs its own program.
        unlock()
        close(descriptor)
    }

    static func error() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

    // MARK: Locks

    /// Whether the lock was had within `patience`. A recording or an export holds its lock for as
    /// long as it takes, and the store its own for a moment, which is what the patience is for.
    func lock(_ lock: Lock, patience: Duration) throws -> Bool {
        let end = ContinuousClock.now + patience
        while flock(descriptor, (lock == .shared ? LOCK_SH : LOCK_EX) | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { throw Self.error() }
            if ContinuousClock.now >= end { return false }
            usleep(2_000)
        }
        return true
    }

    func unlock() { flock(descriptor, LOCK_UN) }

    /// Whether `name` is still this very folder. One that waited for a lock may have been deleted or moved meanwhile.
    func contains(_ directory: ShowDirectory, as name: String) throws -> Bool { try info(name)?.identity == directory.info().identity }

    // MARK: Looking

    /// What this folder itself is.
    func info() throws -> stat {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw Self.error() }
        return info
    }

    /// What is at `name`, a link being just a link; nil when nothing is.
    func info(_ name: String) throws -> stat? {
        var info = stat()
        if fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return info }
        guard errno == ENOENT else { throw Self.error() }
        return nil
    }

    func names() throws -> [String] {
        // Another descriptor, since reading moves its position and closing the stream closes it.
        let copy = openat(descriptor, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        // Deleted while it was held: nothing is in it.
        if copy < 0, errno == ENOENT { return [] }
        guard copy >= 0 else { throw Self.error() }
        guard let stream = fdopendir(copy) else {
            let error = Self.error()
            close(copy)
            throw error
        }
        defer { closedir(stream) }
        var names: [String] = []
        errno = 0
        while let entry = readdir(stream) {
            let name = UnsafeRawPointer(entry).advanced(by: MemoryLayout<dirent>.offset(of: \.d_name)!)
            names.append(String(cString: name.assumingMemoryBound(to: CChar.self)))
            errno = 0
        }
        guard errno == 0 else { throw Self.error() }
        return names.filter { $0 != "." && $0 != ".." }.sorted()
    }

    /// The folder `name`; nil when there is none, a link or a file by that name included.
    func directory(_ name: String) throws -> ShowDirectory? {
        guard try info(name)?.kind == S_IFDIR else { return nil }
        do { return try ShowDirectory(descriptor: openat(descriptor, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)) } catch let error as POSIXError
            where [.ENOENT, .ENOTDIR, .ELOOP].contains(error.code) { return nil }
    }

    /// Every regular file below, as a path from here, with its size.
    func files() throws -> [(path: String, bytes: Int)] {
        try names().flatMap { name -> [(path: String, bytes: Int)] in
            guard let info = try info(name) else { return [] }
            if info.kind == S_IFREG { return [(name, Int(info.st_size))] }
            return try directory(name)?.files().map { ("\(name)/\($0.path)", $0.bytes) } ?? []
        }
    }

    // MARK: Files

    /// The folder holding `path` and the name in it; nil when a folder on the way is missing or a link.
    private func locate(_ path: String, creating: Bool = false) throws -> (folder: ShowDirectory, name: String)? {
        var parts = path.split(separator: "/").map(String.init)
        guard let name = parts.popLast() else { return nil }
        var folder = self
        for part in parts {
            if creating { try folder.makeDirectory(part) }
            guard let next = try folder.directory(part) else { return nil }
            folder = next
        }
        return (folder, name)
    }

    /// The regular file at `path`, to read; nil when there is none, or a link on the way.
    func file(_ path: String) throws -> FileHandle? {
        guard let (folder, name) = try locate(path) else { return nil }
        return try folder.readable(name)
    }

    private func readable(_ name: String) throws -> FileHandle? {
        guard try info(name)?.kind == S_IFREG else { return nil }
        // Not blocking, in case a pipe took its place.
        let file = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if file < 0, errno == ENOENT || errno == ELOOP { return nil }
        guard file >= 0 else { throw Self.error() }
        return FileHandle(fileDescriptor: file, closeOnDealloc: true)
    }

    func makeDirectory(_ name: String) throws {
        guard mkdirat(descriptor, name, 0o700) == 0 || errno == EEXIST else { throw Self.error() }
    }

    /// Copies what `source` holds to a new file at `path`, creating the folders on the way.
    func copy(_ source: FileHandle, to path: String) throws {
        guard let (folder, name) = try locate(path, creating: true) else { throw ShowStoreError.unsafeFile }
        try folder.create(name) { file in
            // Not `FileHandle.read`, whose buffers would pile up for the length of a video.
            let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 1 << 20, alignment: 1)
            defer { buffer.deallocate() }
            while true {
                let count = read(source.fileDescriptor, buffer.baseAddress, buffer.count)
                if count < 0, errno == EINTR { continue }
                guard count >= 0 else { throw Self.error() }
                if count == 0 { return }
                try file.write(UnsafeRawBufferPointer(rebasing: buffer[..<count]))
            }
        }
    }

    /// Replaces the file at `path` whole: a crash leaves the old one or the new one.
    func write(_ data: Data, to path: String) throws {
        guard let (folder, name) = try locate(path) else { throw ShowStoreError.unsafeFile }
        // One left by a crash goes first, rather than being written over: only a new file is surely nobody else's.
        let temporary = ".writing"
        var bytes = 0
        try folder.remove(named: temporary, reclaimed: &bytes)
        try folder.create(temporary) { file in try data.withUnsafeBytes { try file.write($0) } }
        try folder.move(temporary, to: folder, as: name)
    }

    private struct NewFile {
        let descriptor: Int32
        /// By hand, because `FileHandle` reports a full disk as something other than `ENOSPC`.
        func write(_ bytes: UnsafeRawBufferPointer) throws {
            var done = 0
            while done < bytes.count {
                let count = Foundation.write(descriptor, bytes.baseAddress! + done, bytes.count - done)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw ShowDirectory.error() }
                done += count
            }
        }
    }

    private func create(_ name: String, _ fill: (NewFile) throws -> Void) throws {
        let new = openat(descriptor, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard new >= 0 else { throw Self.error() }
        defer { close(new) }
        try fill(NewFile(descriptor: new))
        guard fsync(new) == 0 else { throw Self.error() }
    }

    /// An empty file whose presence says something. Whether it is there already doesn't matter.
    func mark(_ name: String) throws {
        let file = openat(descriptor, name, O_WRONLY | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Self.error() }
        defer { close(file) }
        guard fsync(file) == 0 else { throw Self.error() }
    }

    /// Leaves every folder and file below to their owner alone, and refuses anything else: a link, a pipe, a
    /// socket, or a file that has another name elsewhere, whose permissions and content aren't only the store's.
    func makePrivate() throws {
        guard fchmod(descriptor, 0o700) == 0 else { throw Self.error() }
        for name in try names() {
            if let folder = try directory(name) { try folder.makePrivate(); continue }
            guard let file = try file(name), try Self.isOnlyName(of: file.fileDescriptor) else { throw ShowStoreError.unsafeFile }
            guard fchmod(file.fileDescriptor, 0o600) == 0 else { throw Self.error() }
        }
    }

    private static func isOnlyName(of file: Int32) throws -> Bool {
        var info = stat()
        guard fstat(file, &info) == 0 else { throw error() }
        return info.st_nlink == 1
    }

    func setModified(ms: Int) throws {
        var times = [timespec(tv_sec: ms / 1_000, tv_nsec: ms % 1_000 * 1_000_000), timespec(tv_sec: ms / 1_000, tv_nsec: ms % 1_000 * 1_000_000)]
        guard futimens(descriptor, &times) == 0 else { throw Self.error() }
    }

    // MARK: Moving and removing

    func move(_ name: String, to folder: ShowDirectory, as newName: String) throws {
        guard renameat(descriptor, name, folder.descriptor, newName) == 0 else { throw Self.error() }
    }

    /// Leaves the file at `path` with nothing in it, which a full disk allows, and adds what that freed to `reclaimed`. One
    /// that has another name elsewhere is left as it is: emptying it would free nothing of the store's.
    func empty(_ path: String, reclaimed: inout Int) throws {
        guard let (folder, name) = try locate(path) else { return }
        try folder.empty(named: name, reclaimed: &reclaimed)
    }

    private func empty(named name: String, reclaimed: inout Int) throws {
        guard let info = try info(name), info.kind == S_IFREG else { return }
        let file = openat(descriptor, name, O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw Self.error() }
        defer { close(file) }
        guard try Self.isOnlyName(of: file) else { return }
        guard ftruncate(file, 0) == 0 else { throw Self.error() }
        reclaimed += Int(info.st_size)
    }

    /// Removes what is at `path`, and everything in it if it is a folder; a link goes, not what it leads to. Adds what
    /// that freed to `reclaimed` as it goes, so a removal that stops halfway still counts. Nothing there is fine.
    func remove(_ path: String, reclaimed: inout Int) throws {
        guard let (folder, name) = try locate(path) else { return }
        try folder.remove(named: name, reclaimed: &reclaimed)
    }

    private func remove(named name: String, reclaimed: inout Int) throws {
        guard let info = try info(name) else { return }
        if let content = try directory(name) {
            for item in try content.names() { try content.remove(named: item, reclaimed: &reclaimed) }
        }
        if unlinkat(descriptor, name, info.kind == S_IFDIR ? AT_REMOVEDIR : 0) == 0 {
            // A file with another name elsewhere still takes its room.
            if info.kind == S_IFREG, info.st_nlink == 1 { reclaimed += Int(info.st_size) }
        } else if errno != ENOENT { throw Self.error() }
    }
}

extension stat {
    struct Identity: Equatable, Sendable {
        let device: dev_t
        let number: ino_t
    }

    var kind: mode_t { st_mode & S_IFMT }
    var identity: Identity { Identity(device: st_dev, number: st_ino) }
    var modifiedMs: Int { Int(st_mtimespec.tv_sec) * 1_000 + Int(st_mtimespec.tv_nsec) / 1_000_000 }
}
