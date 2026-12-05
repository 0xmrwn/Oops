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

    static func arguments(catalog: URL) throws -> [String] {
        ["app-server", "--listen", "stdio://", "--strict-config", "--disable", "remote_control",
         "--disable", "shell_tool", "--disable", "apps", "--disable", "plugins", "--disable", "multi_agent",
         "--disable", "image_generation", "--disable", "hooks", "--disable", "goals", "--disable", "view_image",
         "--disable", "default_mode_request_user_input", "--disable", "code_mode", "--disable", "code_mode_only",
         "--disable", "tool_suggest", "--disable", "deferred_executor", "--disable", "skill_search",
         "--enable", "skip_host_skill_discovery", "--enable", "omit_skill_descriptions", "--config", "web_search=\"disabled\"",
         "--config", "approval_policy=\"never\"", "--config", "project_doc_max_bytes=0",
         "--config", "tools.experimental_request_user_input.enabled=false", "--config", "tools.update_plan.enabled=false",
         "--config", "model_catalog_json=" + (try tomlString(catalog.path))]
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
        let catalog = folder.url.appendingPathComponent("catalog.json")
        try Data(CodexActionPolicy.catalog.utf8).write(to: catalog, options: .atomic)
        try Task.checkCancellation()
        let flags = try CodexAgent.arguments(catalog: catalog)
        var childEnvironment = environment.hostEnvironment
        let inheritedPath = childEnvironment["PATH"] ?? "/usr/bin:/bin"
        childEnvironment["PATH"] = executable.deletingLastPathComponent().path + ":" + inheritedPath
        try await CodexActionPolicy.checkVersion(executable: executable, folder: folder.url, environment: childEnvironment,
                                                home: codexHome, grace: environment.grace)
        try Task.checkCancellation()
        let process: ClaudeAgentProcess
        do {
            process = try ClaudeAgentProcess(executable: executable, arguments: flags, folder: folder.url,
                                             environment: childEnvironment, providerPrefixes: [],
                                             extraEnvironment: ["CODEX_HOME": codexHome.path, "CODEX_INTERNAL_APP_SERVER_REMOTE_CONTROL_DISABLED": "1"])
        } catch {
            throw CorrectionError.failure(.setup, "Oops couldn’t start the Codex CLI. Check its installation in Terminal.")
        }
        process.send(CodexActionSession.initialize + "\n", close: false)
        updates.yield(.step(.starting))
        let answer: String
        do {
            answer = try await withDeadline(limit, orThrow: ClaudeAgentError.timedOut, sleep: environment.sleep) {
                var session = CodexActionSession(folder: folder.url)
                for try await line in process.lines {
                    try Task.checkCancellation()
                    switch try session.receive(line, request: request) {
                    case .none: break
                    case .send(let json): process.send(json + "\n", close: false)
                    case .thinking: updates.yield(.step(.thinking))
                    case .completed(let raw):
                        process.closeInput()
                        guard try await process.succeeded() else { throw ClaudeAgentError.stopped }
                        return raw
                    }
                }
                throw CodexActionSession.failure(try await process.diagnostics())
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
}
