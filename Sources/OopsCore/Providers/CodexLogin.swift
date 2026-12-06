import Darwin
import Foundation

/// The command pasted into Terminal. Exec replaces this helper with the native Codex login flow while preserving the lock.
public enum CodexLogin {
    public static let argument = "--oops-codex-login"

    public static func command(launcher: URL, executable: URL) -> String {
        func quote(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return "\(quote(launcher.path)) \(argument) \(quote(executable.path))"
    }

    public static func run(executable: String) -> Never {
        do { try signIn(executable: executable, home: CodexAgent.home) }
        catch {
            let message = (error as? CorrectionError)?.localizedDescription
                ?? "Oops couldn’t start the Codex CLI sign-in. Check its installation and try again."
            try? FileHandle.standardError.write(contentsOf: Data((message + "\n").utf8))
        }
        exit(EXIT_FAILURE)
    }

    private static func signIn(executable: String, home: URL) throws {
        guard executable.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: executable) else {
            throw ClaudeAgentError.notInstalled
        }
        guard CodexActionPolicy.permitsLocalConfiguration() else {
            throw CorrectionError.failure(.setup, "Oops doesn’t support this Mac’s managed Codex settings.")
        }
        let lock = try CodexProfile.acquire(home)
        defer { close(lock) }
        guard fcntl(lock, F_SETFD, 0) == 0 else { throw ClaudeAgentError.sandboxUnavailable }
        let allowed: Set = ["HOME", "USER", "LOGNAME", "SHELL", "TERM", "LANG", "TMPDIR", "PATH"]
        var environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) || $0.key.hasPrefix("LC_") }
        environment["CODEX_HOME"] = home.path
        let argv = [executable, "-c", "cli_auth_credentials_store=\"file\"", "login"].map { strdup($0) }
        let envp = environment.map { strdup("\($0.key)=\($0.value)") }
        defer {
            for argument in argv { free(argument) }
            for variable in envp { free(variable) }
        }
        guard argv.allSatisfy({ $0 != nil }), envp.allSatisfy({ $0 != nil }) else { throw ClaudeAgentError.stopped }
        var arguments = argv + [nil], variables = envp + [nil]
        _ = execve(executable, &arguments, &variables)
        throw ClaudeAgentError.notInstalled
    }
}
