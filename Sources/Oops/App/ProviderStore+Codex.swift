import Foundation
import OopsCore

extension ProviderStore {
    var codexProblem: String? { CodexAgent.locate() == nil ? "Not installed" : nil }

    func codexRunner() throws -> any AgentRunning {
        guard let executable = CodexAgent.locate() else {
            throw CorrectionError.failure(.setup, "Install the Codex CLI and run codex login in Terminal to use it for actions.")
        }
        return CodexAgentRunner(executable: executable, limit: DebugFlags.agentLimit ?? ClaudeAgent.limit)
    }
}
