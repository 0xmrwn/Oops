import CoreFoundation
import Foundation

/// Narrow compatibility contract for the CLI's externally observable behavior.
enum CodexActionPolicy {
    static let version = "codex-cli 0.174.0"
    private static let apiModel = "gpt-5.5"
    private static let personalModel = "gpt-6.2-sol"

    /// Keep each model's request defaults while removing metadata that would expose tools.
    static var catalog: String {
        """
        {"models":[\(restrictedModel(apiModel, effort: "medium")),\(restrictedModel(personalModel, effort: "low"))]}
        """
    }

    private static func restrictedModel(_ slug: String, effort: String) -> String {
        """
        {"slug":"\(slug)","display_name":"Codex for Oops",
        "default_reasoning_level":"\(effort)","supported_reasoning_levels":[{"effort":"\(effort)","description":"Default reasoning"}],
        "default_reasoning_summary":"none","support_verbosity":true,"default_verbosity":"low",
        "shell_type":"disabled","visibility":"list","supported_in_api":true,"priority":0,
        "include_apps_usage_instructions":false,"apply_patch_tool_type":null,
        "truncation_policy":{"mode":"tokens","limit":10000},"experimental_supported_tools":[],
        "input_modalities":["text"],"tool_mode":"direct",
        "base_instructions":"Perform the requested text transformation and return the result in the given schema."}
        """
    }

    static func permitsLocalConfiguration() -> Bool {
        // Administrator settings can outrank CLI arguments. Do not start a run on those installations.
        let files = FileManager.default
        do {
            _ = try files.attributesOfItem(atPath: "/etc/codex")
            return false
        } catch let error as NSError {
            guard error.domain == NSCocoaErrorDomain, error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError else {
                return false
            }
        }
        let domain = "com.openai.codex" as CFString
        guard CFPreferencesAppSynchronize(domain) else { return false }
        return !CFPreferencesAppValueIsForced("config_toml_base64" as CFString, domain)
            && !CFPreferencesAppValueIsForced("requirements_toml_base64" as CFString, domain)
    }

    enum Account: Equatable {
        case apiKey
        case personal(user: String, workspace: String, backend: String, plan: String)

        func actionModel() throws -> String {
            switch self {
            case .apiKey: return CodexActionPolicy.apiModel
            case let .personal(_, _, _, plan):
                if ["plus", "pro", "prolite", "promax"].contains(plan.lowercased()) { return CodexActionPolicy.personalModel }
                throw CorrectionError.failure(
                    .setup, "Oops needs a ChatGPT Plus or Pro account for Codex Actions. No text was sent."
                )
            }
        }
    }

    private static let unverifiedAccount = CorrectionError.failure(
        .setup, "Oops couldn’t verify the Codex account. No text was sent."
    )

    static func confirmAccount(_ result: [String: Any]) throws -> Account {
        guard let account = result["account"] as? [String: Any], let type = account["type"] as? String else {
            if result["account"] is NSNull {
                throw CorrectionError.failure(.signIn, "Use the Codex CLI sign-in command in Providers, then try the action again.")
            }
            throw unverifiedAccount
        }
        if type == "apiKey" { return .apiKey }
        let personalPlans: Set = ["free", "go", "plus", "pro", "prolite", "promax"]
        guard type == "chatgpt", let plan = account["planType"] as? String, personalPlans.contains(plan.lowercased()) else {
            throw CorrectionError.failure(.setup, "Oops supports personal Codex accounts, not managed or unverified accounts. No text was sent.")
        }
        guard let user = result["userId"] as? String, !user.isEmpty, let route = result["workspaceRouting"] as? [String: Any],
              let workspace = route["chatgptAccountId"] as? String, !workspace.isEmpty, let backend = route["backendOrigin"] as? String,
              let origin = URL(string: backend), origin.scheme == "https", origin.host == "chatgpt.com" else { throw unverifiedAccount }
        return .personal(user: user, workspace: workspace, backend: backend, plan: plan)
    }

    static func checkVersion(executable: URL, folder: URL, environment: [String: String], home: URL, grace: Duration) async throws {
        let process = try ClaudeAgentProcess(executable: executable, arguments: ["--version"], folder: folder,
                                             environment: environment, providerPrefixes: [], extraEnvironment: ["CODEX_HOME": home.path])
        process.send("")
        do {
            let timeout = CorrectionError.failure(.setup, "The Codex CLI version check timed out. No text was sent.")
            try await withDeadline(.seconds(3), orThrow: timeout) {
                var reported = [String]()
                for try await line in process.lines {
                    let text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { reported.append(text) }
                }
                let success = try await process.succeeded()
                guard success, reported == [version] else {
                    throw CorrectionError.failure(.setup, "Oops currently supports Codex CLI 0.174.0. No text was sent.")
                }
            }
        } catch {
            await process.end(grace: grace)
            throw error
        }
        await process.end(grace: grace)
    }
}
