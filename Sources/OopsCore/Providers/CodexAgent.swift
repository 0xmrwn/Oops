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

    /// Separate from the normal Codex home so its global AGENTS.md is never included in an Oops request.
    public static var home: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Oops/Codex", isDirectory: true)
    }

    public static func loginCommand(executable: URL, home: URL = CodexAgent.home) -> String {
        func quote(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let directory = quote(home.path)
        return "/bin/mkdir -p -m 700 \(directory) && CODEX_HOME=\(directory) \(quote(executable.path)) login"
    }

    static func arguments(folder: URL, schema: URL, output: URL, catalog: URL) throws -> [String] {
        ["--ask-for-approval", "never", "exec", "--ephemeral", "--ignore-user-config", "--ignore-rules",
         "--skip-git-repo-check", "--sandbox", "read-only", "--json", "--color", "never",
         "--cd", folder.path, "--output-schema", schema.path, "--output-last-message", output.path,
         "--disable", "shell_tool", "--disable", "apps", "--disable", "plugins", "--disable", "multi_agent",
         "--disable", "image_generation", "--disable", "hooks", "--disable", "goals", "--disable", "view_image",
         "--disable", "default_mode_request_user_input", "--disable", "code_mode", "--disable", "code_mode_only",
         "--disable", "tool_suggest", "--disable", "deferred_executor", "--disable", "skill_search",
         "--enable", "skip_host_skill_discovery", "--enable", "omit_skill_descriptions", "--config", "web_search=\"disabled\"",
         "--config", "approval_policy=\"never\"", "--config", "project_doc_max_bytes=0",
         "--config", "tools.experimental_request_user_input.enabled=false", "--config", "tools.update_plan.enabled=false",
         "--model", CodexActionPolicy.model, "--config", "model_catalog_json=" + (try tomlString(catalog.path)), "-"]
    }

    private static func tomlString(_ value: String) throws -> String {
        // JSON string escaping is valid for this absolute path when slashes aren't escaped.
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}

/// A one-shot transport. The process registry stays empty until a run starts and shares the app's quit cleanup.
public struct CodexAgentRunner: AgentRunning {
    private let executable: URL, codexHome: URL, environment: ClaudeAgentEnvironment, limit: Duration

    public init(executable: URL, home: URL = CodexAgent.home, environment: ClaudeAgentEnvironment = .live,
                limit: Duration = ClaudeAgent.limit) {
        self.executable = executable
        codexHome = home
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
        guard CodexActionPolicy.permitsLocalConfiguration() else {
            throw CorrectionError.failure(.setup, "Oops can’t verify isolation with this Mac’s managed Codex settings. No text was sent.")
        }
        try prepareHome()
        let folder = try ClaudeAgentFolder.make(in: environment.runs, skills: nil)
        defer { folder.remove() }
        let schema = folder.url.appendingPathComponent("schema.json")
        let output = folder.url.appendingPathComponent("answer.json")
        let catalog = folder.url.appendingPathComponent("catalog.json")
        let data = try JSONSerialization.data(withJSONObject: ActionPrompt.schema)
        try data.write(to: schema, options: .atomic)
        try Data(CodexActionPolicy.catalog.utf8).write(to: catalog, options: .atomic)
        try Task.checkCancellation()
        let flags = try CodexAgent.arguments(folder: folder.url, schema: schema, output: output, catalog: catalog)
        var childEnvironment = environment.hostEnvironment
        let inheritedPath = childEnvironment["PATH"] ?? "/usr/bin:/bin"
        childEnvironment["PATH"] = executable.deletingLastPathComponent().path + ":" + inheritedPath
        try await CodexActionPolicy.checkVersion(executable: executable, folder: folder.url, environment: childEnvironment,
                                                home: codexHome, grace: environment.grace)
        try Task.checkCancellation()
        try await CodexActionPolicy.checkAccount(executable: executable, folder: folder.url, environment: childEnvironment,
                                                home: codexHome, grace: environment.grace)
        try Task.checkCancellation()
        let process: ClaudeAgentProcess
        do {
            process = try ClaudeAgentProcess(executable: executable, arguments: flags, folder: folder.url,
                                             environment: childEnvironment, providerPrefixes: [],
                                             extraEnvironment: ["CODEX_HOME": codexHome.path])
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
                    throw try await Self.failure(process, terminalFailure: events.failure)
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

    private func prepareHome() throws {
        let files = FileManager.default
        try files.createDirectory(at: codexHome, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let root = try codexHome.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard root.isDirectory == true, root.isSymbolicLink != true else { throw ClaudeAgentError.sandboxUnavailable }
        for name in ["config.toml", "environments.toml", "AGENTS.override.md", "AGENTS.md"] {
            guard !files.fileExists(atPath: codexHome.appendingPathComponent(name).path) else {
                throw CorrectionError.failure(.setup, "Oops needs a Codex home without custom settings or agent instructions. Check its setup in Providers.")
            }
        }
    }

    private static func failure(_ process: ClaudeAgentProcess, terminalFailure: CodexAgentEvents.Failure?) async throws -> any Error {
        let kind: CodexAgentEvents.Failure?
        if let terminalFailure, terminalFailure != .other {
            kind = terminalFailure
        } else {
            kind = CodexAgentEvents.Failure.classify(try await process.diagnostics())
        }
        switch kind {
        case .signIn?:
            return CorrectionError.failure(.signIn, "Use the Codex CLI sign-in command in Providers, then try the action again.")
        case .sandbox?: return ClaudeAgentError.sandboxUnavailable
        default: return ClaudeAgentError.stopped
        }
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
