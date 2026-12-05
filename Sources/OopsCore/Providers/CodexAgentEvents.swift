import Foundation

/// Categorize diagnostics without keeping or displaying CLI output that may contain account or draft details.
enum CodexAgentFailure {
    case signIn, sandbox, other

    static func classify(_ message: String?) -> Self {
        let text = (message ?? "").lowercased()
        let auth = ["not logged in", "unauthorized", "authentication required", "token expired", "refresh token", "status 401"]
        if auth.contains(where: { text.contains($0) }) { return .signIn }
        if text.contains("sandbox") { return .sandbox }
        return .other
    }
}
