import Foundation

public enum CodexAgent {
    /// A filesystem lookup only: opening settings or sitting idle must not spawn Codex.
    public static func locate(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                              environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        let homeBins = [".local/bin", ".bun/bin", ".npm-global/bin"].map { home.appendingPathComponent($0).path }
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        let bins = path + homeBins + ["/opt/homebrew/bin", "/usr/local/bin"]
        return bins.lazy.map { URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent("codex") }
            .first { url in
                var directory: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
                    && FileManager.default.isExecutableFile(atPath: url.path)
            }
    }

    static func arguments(folder: URL, schema: URL, output: URL) -> [String] {
        ["--ask-for-approval", "never", "exec", "--ephemeral", "--ignore-user-config", "--ignore-rules",
         "--skip-git-repo-check", "--sandbox", "read-only", "--json", "--color", "never",
         "--cd", folder.path, "--output-schema", schema.path, "--output-last-message", output.path,
         "--disable", "shell_tool", "--disable", "apps", "--disable", "plugins", "--disable", "multi_agent",
         "--disable", "image_generation", "--config", "web_search=\"disabled\"", "-"]
    }
}

/// A one-shot transport. The process registry stays empty until a run starts and shares the app's quit cleanup.
public struct CodexAgentRunner: AgentRunning {
    private let executable: URL, environment: ClaudeAgentEnvironment, limit: Duration

    public init(executable: URL, environment: ClaudeAgentEnvironment = .live, limit: Duration = ClaudeAgent.limit) {
        self.executable = executable
        self.environment = environment
        self.limit = limit
    }

    public func run(_ request: ClaudeAgentRequest) -> AsyncThrowingStream<ClaudeAgentUpdate, Error> {
        AsyncThrowingStream { updates in
            let task = Task {
                do {
                    try await perform(request, updates: updates)
                    updates.finish()
                } catch { updates.finish(throwing: error) }
            }
            updates.onTermination = { _ in task.cancel() }
        }
    }

    private func perform(_ request: ClaudeAgentRequest, updates: AsyncThrowingStream<ClaudeAgentUpdate, Error>.Continuation) async throws {
        guard environment.sandboxAvailable() else { throw ClaudeAgentError.sandboxUnavailable }
        let folder = try ClaudeAgentFolder.make(in: environment.runs, skills: nil)
        defer { folder.remove() }
        let schema = folder.url.appendingPathComponent("schema.json")
        let output = folder.url.appendingPathComponent("answer.json")
        let data = try JSONSerialization.data(withJSONObject: ActionPrompt.schema)
        try data.write(to: schema, options: .atomic)
        try Task.checkCancellation()
        let flags = CodexAgent.arguments(folder: folder.url, schema: schema, output: output)
        var childEnvironment = environment.hostEnvironment
        let inheritedPath = childEnvironment["PATH"] ?? "/usr/bin:/bin"
        childEnvironment["PATH"] = executable.deletingLastPathComponent().path + ":" + inheritedPath
        let process: ClaudeAgentProcess
        do {
            process = try ClaudeAgentProcess(executable: executable, arguments: flags, folder: folder.url,
                                             environment: childEnvironment, providerPrefixes: [])
        } catch {
            throw CorrectionError.failure(.setup, "Oops couldn’t start the Codex CLI. Check its installation in Terminal.")
        }
        process.send(request.instructions + "\n\n" + request.input)
        updates.yield(.step(.starting))
        let answer: String
        do {
            answer = try await withDeadline(limit, orThrow: ClaudeAgentError.timedOut, sleep: environment.sleep) {
                var events = CodexAgentEvents()
                for try await line in process.lines {
                    try Task.checkCancellation()
                    if let step = events.read(line) { updates.yield(.step(step)) }
                }
                let exitedSuccessfully = try await process.succeeded()
                guard events.succeeded, exitedSuccessfully else {
                    throw try await Self.failure(process)
                }
                return try Self.readAnswer(output)
            }
        } catch {
            await process.end(grace: environment.grace)
            throw error
        }
        await process.end(grace: environment.grace)
        try Task.checkCancellation()
        updates.yield(.step(.done))
        updates.yield(.answer(answer))
    }

    private static func failure(_ process: ClaudeAgentProcess) async throws -> any Error {
        let diagnostic = try await process.diagnostics().lowercased()
        if diagnostic.contains("not logged in") || diagnostic.contains("unauthorized") || diagnostic.contains("authentication required") {
            return CorrectionError.failure(.signIn, "Sign in with codex login in Terminal, then try the action again.")
        }
        if diagnostic.contains("sandbox") { return ClaudeAgentError.sandboxUnavailable }
        return ClaudeAgentError.stopped
    }

    private static func readAnswer(_ output: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: output)
        defer { try? handle.close() }
        let limit = 1_000_000
        guard let bytes = try handle.read(upToCount: limit + 1), bytes.count <= limit,
              let raw = String(data: bytes, encoding: .utf8) else { throw ActionOutputError.malformed }
        _ = try ActionPrompt.decode(raw, draft: "")
        return raw
    }
}
