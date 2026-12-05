import Foundation

/// JSONL is for progress and terminal status; the output file, not any individual message event, is the answer.
struct CodexAgentEvents {
    enum Failure: Equatable {
        case signIn, sandbox, other

        static func classify(_ message: String?) -> Self {
            let text = (message ?? "").lowercased()
            let auth = ["not logged in", "unauthorized", "authentication required", "token expired", "refresh token", "status 401"]
            if auth.contains(where: { text.contains($0) }) { return .signIn }
            if text.contains("sandbox") { return .sandbox }
            return .other
        }
    }

    private(set) var started = false, completed = false
    private(set) var failure: Failure?

    mutating func read(_ line: Data) -> ClaudeAgentStep? {
        guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return nil }
        switch object["type"] as? String {
        case "turn.started":
            guard !started else { return nil }
            started = true
            return .thinking
        case "turn.completed":
            completed = true
        case "turn.failed":
            let error = object["error"] as? [String: Any]
            failure = Failure.classify(error?["message"] as? String)
        default: break
        }
        return nil
    }

    var succeeded: Bool { started && completed && failure == nil }
}
