import Darwin
import Foundation

/// Both Oops Actions and the Oops terminal sign-in command use the same OS-scoped lock.
enum CodexProfile {
    static func prepare(_ home: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(home.path, &info) == 0, info.st_uid == geteuid(), info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_mode & 0o077 == 0 else { throw ClaudeAgentError.sandboxUnavailable }
        for name in ["config.toml", "environments.toml", "AGENTS.override.md", "AGENTS.md"] {
            guard !files.fileExists(atPath: home.appendingPathComponent(name).path) else {
                throw CorrectionError.failure(.setup, "Oops needs a Codex home without custom settings or agent instructions. Check its setup in Providers.")
            }
        }
    }

    static func acquire(_ home: URL) throws -> Int32 {
        try prepare(home)
        let path = home.appendingPathComponent(".oops-auth.lock").path
        let descriptor = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw ClaudeAgentError.sandboxUnavailable }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == geteuid(), info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              info.st_mode & 0o077 == 0 else {
            close(descriptor)
            throw ClaudeAgentError.sandboxUnavailable
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            throw CorrectionError.failure(.setup, "Finish signing in to Codex or let the current Action finish before trying again.")
        }
        // Never unlink the lock file: another opener must always refer to the same inode.
        return descriptor
    }
}
