import Foundation

/// A single, ephemeral stdio thread. No draft is written during account or thread validation.
struct CodexActionSession {
    private var next = 1, account: CodexActionPolicy.Account?, thread: String?, turn: String?
    private var early = [Data](), earlyBytes = 0
    let folder: URL

    init(folder: URL) { self.folder = folder }

    static let initialize = #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"oops","title":"Oops","version":"0.0.0"},"capabilities":{"experimentalApi":true}}}"#

    enum Step {
        case none, send(String), thinking, completed(String)
    }

    var stoppedBeforeCompletion: String {
        switch next {
        case 1: "Codex CLI closed before it finished starting."
        case 2, 4: "Codex CLI closed before it verified the account."
        case 3: "Codex CLI closed before it opened an isolated session."
        case 5: "Codex CLI closed before it accepted the action."
        default: "Codex CLI closed before the action finished."
        }
    }

    private var requestRejected: String {
        switch next {
        case 1: "Codex CLI rejected startup."
        case 2, 4: "Codex CLI couldn’t verify the account."
        case 3: "Codex CLI couldn’t open an isolated session."
        default: "Codex CLI rejected the action before it started."
        }
    }

    private static let invalidReply = CorrectionError.message(
        "Codex CLI sent an unexpected reply. Nothing was changed."
    )

    mutating func receive(_ line: Data, request: ClaudeAgentRequest) throws -> Step {
        guard let event = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { throw Self.invalidReply }
        if let method = event["method"] as? String {
            if event["id"] != nil { throw ClaudeAgentError.sandboxUnavailable }
            let params = event["params"] as? [String: Any] ?? [:]
            if next == 5, let thread, params["threadId"] as? String == thread {
                earlyBytes += line.count
                guard early.count < 256, earlyBytes <= 256_000 else { throw Self.invalidReply }
                early.append(line)
                return .none
            }
            return try notification(method, params: params)
        }
        guard event["id"] as? Int == next else { throw Self.invalidReply }
        guard let result = event["result"] as? [String: Any] else {
            throw Self.failure((event["error"] as? [String: Any])?["message"] as? String, fallback: requestRejected)
        }
        next += 1
        switch next {
        case 2:
            guard let agent = result["userAgent"] as? String, agent.hasPrefix("oops/0.174.0 ") else {
                throw CorrectionError.failure(.setup, "Oops currently supports Codex CLI 0.174.0. No text was sent.")
            }
            return .send(#"{"method":"initialized"}"# + "\n" + Self.accountRequest(id: 2))
        case 3:
            let verified = try CodexActionPolicy.confirmAccount(result)
            account = verified
            return try .send(Self.message(id: 3, method: "thread/start", params: [
                "cwd": folder.path, "model": verified.actionModel(), "modelProvider": "openai", "approvalPolicy": "never",
                "sandbox": "read-only", "ephemeral": true, "environments": [], "dynamicTools": [],
            ]))
        case 4:
            guard let account, let value = result["thread"] as? [String: Any], value["ephemeral"] as? Bool == true,
                  let id = value["id"] as? String, !id.isEmpty,
                  result["cwd"] as? String == folder.path, result["model"] as? String == (try account.actionModel()),
                  result["modelProvider"] as? String == "openai", result["approvalPolicy"] as? String == "never",
                  let sources = result["instructionSources"] as? [String], sources.isEmpty,
                  let sandbox = result["sandbox"] as? [String: Any], sandbox["type"] as? String == "readOnly",
                  sandbox["networkAccess"] as? Bool == false else { throw ClaudeAgentError.sandboxUnavailable }
            thread = id
            return .send(Self.accountRequest(id: 4))
        case 5:
            guard let thread, try CodexActionPolicy.confirmAccount(result) == account else { throw Self.accountChanged }
            return try .send(Self.message(id: 5, method: "turn/start", params: [
                "threadId": thread, "environments": [], "outputSchema": ActionPrompt.schema,
                "input": [["type": "text", "text": request.instructions + "\n\n" + request.input, "textElements": []]],
            ]))
        case 6:
            guard let value = result["turn"] as? [String: Any], let id = value["id"] as? String, !id.isEmpty else {
                throw Self.invalidReply
            }
            turn = id
            let pending = early
            early.removeAll()
            for line in pending {
                if case let .completed(answer) = try receive(line, request: request) { return .completed(answer) }
            }
            return .thinking
        default: throw Self.invalidReply
        }
    }

    private mutating func notification(_ method: String, params: [String: Any]) throws -> Step {
        if method == "account/updated", account != nil, params["reason"] as? String != "workspaceRoutingReady" {
            throw Self.accountChanged
        }
        guard let thread, let turn, params["threadId"] as? String == thread else { return .none }
        let allowed: Set = ["agentMessage", "userMessage", "reasoning"]
        if ["item/started", "item/completed"].contains(method), params["turnId"] as? String == turn {
            guard let item = params["item"] as? [String: Any], let type = item["type"] as? String,
                  allowed.contains(type) else { throw ClaudeAgentError.sandboxUnavailable }
        }
        if method == "turn/completed", let value = params["turn"] as? [String: Any], value["id"] as? String == turn {
            guard value["status"] as? String == "completed" else {
                let failure = value["error"] as? [String: Any]
                throw Self.failure(failure?["message"] as? String, kind: failure?["codexErrorInfo"] as? String,
                                   fallback: "The Codex action didn’t complete.")
            }
            guard let items = value["items"] as? [[String: Any]], items.allSatisfy({ row in
                (row["type"] as? String).map(allowed.contains) == true
            }) else { throw ClaudeAgentError.sandboxUnavailable }
            guard let final = items.last(where: { $0["type"] as? String == "agentMessage" }),
                  final["phase"] as? String != "commentary", let answer = final["text"] as? String else {
                throw ActionOutputError.malformed
            }
            _ = try ActionPrompt.decode(answer, draft: "")
            return .completed(answer)
        }
        return .none
    }

    private static let accountChanged = CorrectionError.failure(.signIn, "The Codex account changed. Try the action again.")

    private static func accountRequest(id: Int) -> String {
        #"{"id":\#(id),"method":"account/read","params":{"refreshToken":false}}"#
    }

    private static func message(id: Int, method: String, params: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: ["id": id, "method": method, "params": params])
        return String(decoding: data, as: UTF8.self)
    }

    static func failure(_ message: String?, kind: String? = nil, fallback: String) -> any Error {
        switch kind {
        case "modelNotFound":
            return CorrectionError.failure(.setup, "Codex could not find the model Oops requires. Nothing was changed.")
        case "rateLimitExceeded", "usageLimitExceeded", "sessionBudgetExceeded",
             "apiKeySpendLimitExceeded", "projectSpendLimitExceeded", "organizationSpendLimitExceeded":
            return CorrectionError.failure(.limit, "Codex reached a usage limit. Nothing was changed.")
        case "unauthorized":
            return CorrectionError.failure(.signIn, "Use the Codex CLI sign-in command in Providers, then try the action again.")
        case "sandboxError":
            return ClaudeAgentError.sandboxUnavailable
        default:
            break
        }
        return switch CodexAgentFailure.classify(message) {
        case .signIn: CorrectionError.failure(.signIn, "Use the Codex CLI sign-in command in Providers, then try the action again.")
        case .sandbox: ClaudeAgentError.sandboxUnavailable
        case .other: CorrectionError.message(fallback + " Nothing was changed.")
        }
    }
}
