import Foundation

/// JSONL is for progress and terminal status; the output file, not any individual message event, is the answer.
struct CodexAgentEvents {
    private(set) var started = false, completed = false, failed = false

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
            failed = true
        default: break
        }
        return nil
    }

    var succeeded: Bool { started && completed && !failed }
}
