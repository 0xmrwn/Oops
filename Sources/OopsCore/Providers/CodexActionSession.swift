import Foundation

/// A single, ephemeral stdio thread. No draft is written during account or thread validation.
struct CodexActionSession {
    private var next = 1, account: CodexActionPolicy.Account?, thread: String?, turn: String?, answer: String?
    let folder: URL

    init(folder: URL) { self.folder = folder }

    static let initialize = #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"oops","title":"Oops","version":"0.0.0"},"capabilities":{"experimentalApi":true}}}"#

    enum Step {
        case none, send(String), thinking, completed(String)
    }

    mutating func receive(_ line: Data, request: ClaudeAgentRequest) throws -> Step {
        guard let event = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { throw ClaudeAgentError.stopped }
        if let method = event["method"] as? String {
            if event["id"] != nil { throw ClaudeAgentError.sandboxUnavailable }
            return try notification(method, params: event["params"] as? [String: Any] ?? [:])
        }
        guard event["id"] as? Int == next else { throw ClaudeAgentError.stopped }
        guard let result = event["result"] as? [String: Any] else {
            throw Self.failure((event["error"] as? [String: Any])?["message"] as? String)
        }
        next += 1
        switch next {
        case 2:
            guard let agent = result["userAgent"] as? String, agent.hasPrefix("oops/0.174.0 ") else {
                throw CorrectionError.failure(.setup, "Oops currently supports Codex CLI 0.174.0. No text was sent.")
            }
            return .send(#"{"method":"initialized"}"# + "\n" + Self.accountRequest(id: 2))
        case 3:
            account = try CodexActionPolicy.confirmAccount(result)
            return try .send(Self.message(id: 3, method: "thread/start", params: [
                "cwd": folder.path, "model": CodexActionPolicy.model, "modelProvider": "openai", "approvalPolicy": "never",
                "sandbox": "read-only", "ephemeral": true, "environments": [], "dynamicTools": [],
            ]))
        case 4:
            guard let value = result["thread"] as? [String: Any], value["ephemeral"] as? Bool == true,
                  let id = value["id"] as? String, !id.isEmpty,
                  result["cwd"] as? String == folder.path, result["model"] as? String == CodexActionPolicy.model,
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
                throw ClaudeAgentError.stopped
            }
            turn = id
            return .thinking
        default: throw ClaudeAgentError.stopped
        }
    }

    private mutating func notification(_ method: String, params: [String: Any]) throws -> Step {
        if method == "account/updated", account != nil, params["reason"] as? String != "workspaceRoutingReady" {
            throw Self.accountChanged
        }
        guard let thread, let turn, params["threadId"] as? String == thread else { return .none }
        if method == "item/completed", params["turnId"] as? String == turn, let item = params["item"] as? [String: Any] {
            switch item["type"] as? String {
            case "agentMessage": answer = item["text"] as? String
            case "userMessage", "reasoning": break
            default: throw ClaudeAgentError.sandboxUnavailable
            }
        }
        if method == "turn/completed", let value = params["turn"] as? [String: Any], value["id"] as? String == turn {
            guard value["status"] as? String == "completed" else {
                throw Self.failure((value["error"] as? [String: Any])?["message"] as? String)
            }
            guard let answer else { throw ActionOutputError.malformed }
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

    static func failure(_ message: String?) -> any Error {
        switch CodexAgentFailure.classify(message) {
        case .signIn: CorrectionError.failure(.signIn, "Use the Codex CLI sign-in command in Providers, then try the action again.")
        case .sandbox: ClaudeAgentError.sandboxUnavailable
        case .other: ClaudeAgentError.stopped
        }
    }
}
