import CoreFoundation
import Foundation

/// Narrow compatibility contract for the CLI's externally observable behavior.
enum CodexActionPolicy {
    static let version = "codex-cli 0.174.0"
    static let model = "gpt-5.5"

    /// Some tools are selected by model metadata, even when their corresponding features are disabled.
    static let catalog = """
    {"models":[{"slug":"\(model)","display_name":"Codex for Oops","supported_reasoning_levels":[],
    "shell_type":"disabled","visibility":"list","supported_in_api":true,"priority":0,
    "include_apps_usage_instructions":false,"support_verbosity":false,"apply_patch_tool_type":null,
    "truncation_policy":{"mode":"tokens","limit":10000},"experimental_supported_tools":[],
    "input_modalities":["text"],"tool_mode":"direct",
    "base_instructions":"Perform the requested text transformation and return the result in the given schema."}]}
    """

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

    /// On-demand local stdio account lookup. No turn is started and no draft is supplied.
    static func checkAccount(executable: URL, folder: URL, environment: [String: String], home: URL, grace: Duration) async throws {
        let flags = ["app-server", "--listen", "stdio://", "--disable", "remote_control", "--disable", "plugins", "--disable", "apps",
                     "--disable", "hooks"]
        // Force ephemeral mode: stdio alone can still resolve persisted remote-control enrollment.
        let local = ["CODEX_HOME": home.path, "CODEX_INTERNAL_APP_SERVER_REMOTE_CONTROL_DISABLED": "1"]
        let process = try ClaudeAgentProcess(executable: executable, arguments: flags, folder: folder,
                                             environment: environment, providerPrefixes: [], extraEnvironment: local)
        process.send(#"""
        {"id":1,"method":"initialize","params":{"clientInfo":{"name":"oops","title":"Oops","version":"0.0.0"}}}
        {"method":"initialized"}
        {"id":2,"method":"account/read","params":{"refreshToken":false}}
        """# + "\n", close: false)
        do {
            try await withDeadline(.seconds(8), orThrow: unverifiedAccount) {
                for try await line in process.lines {
                    guard let reply = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], reply["id"] as? Int == 2 else { continue }
                    guard let result = reply["result"] as? [String: Any] else { throw unverifiedAccount }
                    try confirmAccount(result)
                    return
                }
                throw unverifiedAccount
            }
        } catch {
            await process.end(grace: grace)
            throw error
        }
        await process.end(grace: grace)
    }

    private static let unverifiedAccount = CorrectionError.failure(
        .setup, "Oops couldn’t verify the Codex account. No text was sent."
    )

    static func confirmAccount(_ result: [String: Any]) throws {
        guard let account = result["account"] as? [String: Any], let type = account["type"] as? String else {
            if result["account"] is NSNull {
                throw CorrectionError.failure(.signIn, "Use the Codex CLI sign-in command in Providers, then try the action again.")
            }
            throw unverifiedAccount
        }
        if type == "apiKey" { return }
        let personalPlans: Set = ["free", "go", "plus", "pro", "prolite"]
        guard type == "chatgpt", let plan = account["planType"] as? String, personalPlans.contains(plan.lowercased()) else {
            throw CorrectionError.failure(.setup, "Oops supports personal Codex accounts, not managed or unverified accounts. No text was sent.")
        }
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
