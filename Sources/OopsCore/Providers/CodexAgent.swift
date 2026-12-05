import Foundation

public enum CodexAgent {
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
        let process = try ClaudeAgentProcess(executable: executable, arguments: flags, folder: folder.url,
                                             environment: environment.hostEnvironment, providerPrefixes: [])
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
                guard events.succeeded, try await process.succeeded() else { throw ClaudeAgentError.stopped }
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
