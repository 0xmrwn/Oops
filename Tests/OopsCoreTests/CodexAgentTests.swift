import XCTest
@testable import OopsCore

final class CodexAgentTests: XCTestCase {
    func testOlderActionsStillUseClaudeAndCodexDoesNotClaimClaudeTools() throws {
        let legacy = Data(#"{"searchWeb":true,"runCommands":true,"usesSetup":true}"#.utf8)
        var run = try JSONDecoder().decode(ActionAgentRun.self, from: legacy)
        XCTAssertFalse(run.usesCodex)
        run.harness = .codex
        let restored = try JSONDecoder().decode(ActionAgentRun.self, from: JSONEncoder().encode(run))
        XCTAssertEqual(restored, run)
        let summary = ActionRunSummary.agent(model: "Not a Codex model", effort: "high", restored, problem: nil)
        XCTAssertEqual(summary.provider, "Codex CLI")
        XCTAssertEqual(summary.text, "Codex CLI")
        XCTAssertEqual(summary.permissions, [])
    }

    func testLoginCommandQuotesTheResolvedExecutable() {
        let executable = URL(fileURLWithPath: "/opt/My Tools/codex")
        let launcher = URL(fileURLWithPath: "/Users/O'Neil/Oops")
        let command = CodexLogin.command(launcher: launcher, executable: executable)
        XCTAssertTrue(command.hasSuffix("--oops-codex-login '/opt/My Tools/codex'"))
        XCTAssertTrue(command.hasPrefix("'/Users/O'\\''Neil/Oops'"))
    }

    func testProfileLockExcludesAnotherActionOrSignIn() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let first = try CodexProfile.acquire(home)
        XCTAssertThrowsError(try CodexProfile.acquire(home))
        close(first)
        let again = try CodexProfile.acquire(home)
        close(again)
    }

    func testTerminalAuthFailureIsRecognizedWithoutStderr() {
        XCTAssertEqual((CodexActionSession.failure("401 Unauthorized", fallback: "Unexpected failure.") as? CorrectionError)?.reason, .signIn)
    }

    func testAccountProofRejectsManagedUnknownAndSignedOutStates() throws {
        XCTAssertEqual(try CodexActionPolicy.confirmAccount(["account": ["type": "apiKey"]]), .apiKey)
        XCTAssertThrowsError(try CodexActionPolicy.confirmAccount(["account": ["type": "chatgpt", "planType": "plus"]]))
        for plan in ["enterprise", "business", "edu", "unknown"] {
            XCTAssertThrowsError(try CodexActionPolicy.confirmAccount(["account": ["type": "chatgpt", "planType": plan]]))
        }
        XCTAssertThrowsError(try CodexActionPolicy.confirmAccount(["account": NSNull()]))
        XCTAssertThrowsError(try CodexActionPolicy.confirmAccount([:]))
    }

    func testRestrictedCatalogPreservesBundledModelRequestDefaults() throws {
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(CodexActionPolicy.catalog.utf8)) as? [String: Any])
        let models = try XCTUnwrap(catalog["models"] as? [[String: Any]])
        XCTAssertEqual(models.count, 2)
        for (slug, effort) in [("gpt-5.5", "medium"), ("gpt-6.2-sol", "low")] {
            let model = try XCTUnwrap(models.first { $0["slug"] as? String == slug })
            XCTAssertEqual(model["default_reasoning_level"] as? String, effort)
            XCTAssertEqual(model["default_reasoning_summary"] as? String, "none")
            XCTAssertEqual(model["support_verbosity"] as? Bool, true)
            XCTAssertEqual(model["default_verbosity"] as? String, "low")
            XCTAssertEqual(model["tool_mode"] as? String, "direct")
            XCTAssertEqual(model["shell_type"] as? String, "disabled")
            XCTAssertTrue(model["apply_patch_tool_type"] is NSNull)
            XCTAssertEqual(model["experimental_supported_tools"] as? [String], [])
        }
    }

    func testPersonalAccountSelectsSupportedModelAndRejectsLegacyThread() throws {
        let request = ClaudeAgentRequest(run: .init(), instructions: "Rewrite", input: "synthetic draft")
        let folder = URL(fileURLWithPath: "/tmp/run")
        let start = #"{"id":1,"result":{"userAgent":"oops/0.174.0 fixture"}}"#
        for plan in ["plus", "pro", "prolite", "promax", "free", "go"] {
            var session = CodexActionSession(folder: folder)
            _ = try session.receive(Data(start.utf8), request: request)
            let account = #"{"id":2,"result":{"account":{"type":"chatgpt","planType":"\#(plan)"},"userId":"fixture-user","workspaceRouting":{"chatgptAccountId":"fixture-workspace","backendOrigin":"https://chatgpt.com"}}}"#
            if ["free", "go"].contains(plan) {
                XCTAssertThrowsError(try session.receive(Data(account.utf8), request: request)) {
                    XCTAssertEqual(($0 as? CorrectionError)?.reason, .setup)
                    XCTAssertEqual($0.localizedDescription, "Oops needs a ChatGPT Plus or Pro account for Codex Actions. No text was sent.")
                }
                continue
            }
            guard case let .send(line) = try session.receive(Data(account.utf8), request: request) else {
                return XCTFail("Expected an isolated thread request")
            }
            let rpc = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            XCTAssertEqual((rpc["params"] as? [String: Any])?["model"] as? String, "gpt-6.2-sol")
            let wrongThread = #"{"id":3,"result":{"thread":{"id":"fixture","ephemeral":true},"cwd":"/tmp/run","model":"gpt-5.5","modelProvider":"openai","approvalPolicy":"never","instructionSources":[],"sandbox":{"type":"readOnly","networkAccess":false}}}"#
            var mismatch = session
            XCTAssertThrowsError(try mismatch.receive(Data(wrongThread.utf8), request: request))
            let matchingThread = wrongThread.replacingOccurrences(of: "gpt-5.5", with: "gpt-6.2-sol")
            guard case let .send(recheck) = try session.receive(Data(matchingThread.utf8), request: request) else {
                return XCTFail("Expected a second account check before sending the draft")
            }
            XCTAssertTrue(recheck.contains("account/read"))
            XCTAssertFalse(recheck.contains(request.input))
        }
    }

    func testOneShotArguments() throws {
        let catalog = URL(fileURLWithPath: "/tmp/agent folder/catalog.json")
        let flags = try CodexAgent.arguments(catalog: catalog)
        XCTAssertEqual(Array(flags.prefix(3)), ["app-server", "--listen", "stdio://"])
        XCTAssertTrue(flags.contains("remote_control"))
        XCTAssertTrue(flags.contains("shell_tool"))
        XCTAssertTrue(flags.contains("model_catalog_json=\"/tmp/agent folder/catalog.json\""))
        XCTAssertFalse(flags.contains("--remote"))
        XCTAssertFalse(flags.contains("daemon"))
    }

    func testTurnRejectionAndFailureDoNotShowProviderDetails() throws {
        let request = ClaudeAgentRequest(run: .init(), instructions: "Rewrite", input: "synthetic draft")
        var session = CodexActionSession(folder: URL(fileURLWithPath: "/tmp/run"))
        let prefix = [
            #"{"id":1,"result":{"userAgent":"oops/0.174.0 fixture"}}"#,
            #"{"id":2,"result":{"account":{"type":"apiKey"}}}"#,
            #"{"id":3,"result":{"thread":{"id":"fixture","ephemeral":true},"cwd":"/tmp/run","model":"gpt-5.5","modelProvider":"openai","approvalPolicy":"never","instructionSources":[],"sandbox":{"type":"readOnly","networkAccess":false}}}"#,
            #"{"id":4,"result":{"account":{"type":"apiKey"}}}"#,
        ]
        for line in prefix { _ = try session.receive(Data(line.utf8), request: request) }
        XCTAssertEqual(session.stoppedBeforeCompletion, "Codex CLI closed before it accepted the action.")
        var rejected = session
        let rejection = #"{"id":5,"error":{"message":"private fixture detail"}}"#
        XCTAssertThrowsError(try rejected.receive(Data(rejection.utf8), request: request)) {
            XCTAssertEqual($0.localizedDescription, "Codex CLI rejected the action before it started. Nothing was changed.")
        }

        let accepted = #"{"id":5,"result":{"turn":{"id":"turn-1"}}}"#
        _ = try session.receive(Data(accepted.utf8), request: request)
        XCTAssertEqual(session.stoppedBeforeCompletion, "Codex CLI closed before the action finished.")
        let failed = #"{"method":"turn/completed","params":{"threadId":"fixture","turn":{"id":"turn-1","status":"failed","error":{"message":"private fixture detail"}}}}"#
        XCTAssertThrowsError(try session.receive(Data(failed.utf8), request: request)) {
            XCTAssertEqual($0.localizedDescription, "The Codex action didn’t complete. Nothing was changed.")
        }

        let providerFailures: [(String, CorrectionError.Reason, String)] = [
            ("modelNotFound", .setup, "Codex could not find the model Oops requires. Nothing was changed."),
            ("rateLimitExceeded", .limit, "Codex reached a usage limit. Nothing was changed."),
        ]
        for (kind, reason, message) in providerFailures {
            let typedFailure = failed.replacingOccurrences(of: #""message":"private fixture detail""#,
                                                            with: #""message":"private fixture detail","codexErrorInfo":"\#(kind)""#)
            XCTAssertThrowsError(try session.receive(Data(typedFailure.utf8), request: request)) {
                XCTAssertEqual(($0 as? CorrectionError)?.reason, reason)
                XCTAssertEqual($0.localizedDescription, message)
            }
        }
    }

    func testManagedAccountChangeStopsBeforeSendingTheDraft() throws {
        let folder = URL(fileURLWithPath: "/tmp/run")
        var session = CodexActionSession(folder: folder)
        let request = ClaudeAgentRequest(run: .init(), instructions: "Rewrite", input: "synthetic draft")
        _ = try session.receive(Data(#"{"id":1,"result":{"userAgent":"oops/0.174.0 fixture"}}"#.utf8), request: request)
        _ = try session.receive(Data(#"{"id":2,"result":{"account":{"type":"apiKey"}}}"#.utf8), request: request)
        let thread = #"{"id":3,"result":{"thread":{"id":"fixture","ephemeral":true},"cwd":"/tmp/run","model":"gpt-5.5","modelProvider":"openai","approvalPolicy":"never","instructionSources":[],"sandbox":{"type":"readOnly","networkAccess":false}}}"#
        _ = try session.receive(Data(thread.utf8), request: request)
        let changed = #"{"id":4,"result":{"account":{"type":"chatgpt","planType":"enterprise"}}}"#
        XCTAssertThrowsError(try session.receive(Data(changed.utf8), request: request))
    }

    func testEarlyCompletionIsReplayedAfterTheTurnIDArrives() throws {
        var session = CodexActionSession(folder: URL(fileURLWithPath: "/tmp/run"))
        let request = ClaudeAgentRequest(run: .init(), instructions: "Rewrite", input: "synthetic draft")
        let prefix = [
            #"{"id":1,"result":{"userAgent":"oops/0.174.0 fixture"}}"#,
            #"{"id":2,"result":{"account":{"type":"apiKey"}}}"#,
            #"{"id":3,"result":{"thread":{"id":"fixture","ephemeral":true},"cwd":"/tmp/run","model":"gpt-5.5","modelProvider":"openai","approvalPolicy":"never","instructionSources":[],"sandbox":{"type":"readOnly","networkAccess":false}}}"#,
            #"{"id":4,"result":{"account":{"type":"apiKey"}}}"#,
            #"{"method":"turn/completed","params":{"threadId":"fixture","turn":{"id":"turn-1","status":"completed","items":[{"type":"agentMessage","text":"{\"text\":\"done\"}"}]}}}"#,
        ]
        for line in prefix { _ = try session.receive(Data(line.utf8), request: request) }
        let acknowledgement = #"{"id":5,"result":{"turn":{"id":"turn-1"}}}"#
        guard case let .completed(answer) = try session.receive(Data(acknowledgement.utf8), request: request) else {
            return XCTFail("Expected early completion after turn correlation")
        }
        XCTAssertEqual(answer, #"{"text":"done"}"#)
    }

    func testRunnerDoesNotStartUntilUsedAndReapsOnSuccess() async throws {
        let updates = try await exercise()
        XCTAssertEqual(updates, [.step(.starting), .step(.thinking), .step(.done), .answer(#"{"text":"rewritten"}"#)])
    }

    func testNonzeroExitDoesNotReturnACompletedAnswer() async throws {
        do {
            _ = try await exercise(trailer: "exit 1")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Codex CLI returned an answer but didn’t exit cleanly. Nothing was changed.")
        }
    }

    func testTimeoutReapsTheProcess() async throws {
        do {
            _ = try await exercise(trailer: "exec /bin/sleep 600", limit: .seconds(2), stall: true)
            XCTFail("Expected timeout")
        } catch { XCTAssertEqual(error as? ClaudeAgentError, .timedOut) }
    }

    func testMalformedOutputDoesNotReturnAnAnswer() async throws {
        do {
            _ = try await exercise(answer: #"not a schema response"#)
            XCTFail("Expected failure")
        } catch { XCTAssertEqual(error as? ActionOutputError, .malformed) }
    }

    func testCancellationReapsTheLiveProcess() async throws {
        let updates = try await exercise(trailer: "exec /bin/sleep 600", cancel: true, stall: true)
        XCTAssertFalse(updates.contains(.step(.done)))
    }

    func testUnauditedVersionNeverReceivesTheDraft() async throws {
        do {
            _ = try await exercise(version: "codex-cli 0.175.0")
            XCTFail("Expected failure")
        } catch { XCTAssertEqual((error as? CorrectionError)?.reason, .setup) }
    }

    private func exercise(trailer: String = "", limit: Duration = .seconds(5), cancel: Bool = false,
                          version: String = CodexActionPolicy.version, stall: Bool = false,
                          answer: String = #"{"text":"rewritten"}"#) async throws -> [ClaudeAgentUpdate] {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let runs = root.appendingPathComponent("runs")
        let executable = root.appendingPathComponent("codex")
        let receipt = root.appendingPathComponent("receipt")
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let answerJSON = String(decoding: try JSONSerialization.data(withJSONObject: answer, options: [.fragmentsAllowed]), as: UTF8.self)
        let script = #"""
        #!/bin/sh
        if [ "$1" = "--version" ]; then
          echo '\#(version)'
          exit 0
        fi
        test "$1" = "app-server" && test "$CODEX_INTERNAL_APP_SERVER_REMOTE_CONTROL_DISABLED" = 1 || exit 1
        read -r initialize
        echo '{"id":1,"result":{"userAgent":"oops/0.174.0 fixture"}}'
        read -r initialized
        read -r account
        echo '{"id":2,"result":{"account":{"type":"apiKey"}}}'
        read -r thread
        printf '{"id":3,"result":{"thread":{"id":"fixture","ephemeral":true},"cwd":"%s","model":"gpt-5.5","modelProvider":"openai","approvalPolicy":"never","instructionSources":[],"sandbox":{"type":"readOnly","networkAccess":false}}}\n' "$(pwd -P)"
        read -r account
        echo '{"id":4,"result":{"account":{"type":"apiKey"}}}'
        read -r turn
        printf '%s\n' "$$" > ../receipt.tmp
        /bin/mv ../receipt.tmp ../../receipt
        echo '{"id":5,"result":{"turn":{"id":"turn-1"}}}'
        if [ '\#(stall)' = true ]; then
          :
          \#(trailer)
        fi
        printf '%s\n' '{"method":"item/completed","params":{"threadId":"fixture","turnId":"turn-1","item":{"type":"agentMessage","text":\#(answerJSON)}}}'
        printf '%s\n' '{"method":"turn/completed","params":{"threadId":"fixture","turn":{"id":"turn-1","status":"completed","items":[{"type":"agentMessage","text":\#(answerJSON)}]}}}'
        /bin/cat >/dev/null
        """# + "\n" + trailer + "\n"
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let environment = ClaudeAgentEnvironment(home: root, runs: runs, sandboxAvailable: { true },
                                                grace: .milliseconds(50), handshake: .seconds(1))
        let runner = CodexAgentRunner(executable: executable, home: root.appendingPathComponent("home"), environment: environment, limit: limit)
        XCTAssertFalse(files.fileExists(atPath: runs.path))
        XCTAssertFalse(files.fileExists(atPath: receipt.path))
        var updates = [ClaudeAgentUpdate]()
        let request = ClaudeAgentRequest(run: .init(), instructions: "Rewrite", input: "<draft>example</draft>")
        if cancel {
            let consumer = Task {
                var captured = [ClaudeAgentUpdate]()
                for try await update in runner.run(request) { captured.append(update) }
                return captured
            }
            do {
                try await withDeadline(.seconds(3), orThrow: ClaudeAgentError.timedOut) {
                    while !FileManager.default.fileExists(atPath: receipt.path) { try await Task.sleep(for: .milliseconds(10)) }
                }
            } catch {
                consumer.cancel()
                throw error
            }
            consumer.cancel()
            let captured = await consumer.result
            try await withDeadline(.seconds(3), orThrow: ClaudeAgentError.timedOut) {
                while (try? FileManager.default.contentsOfDirectory(atPath: runs.path).isEmpty) != true {
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            try assertClean()
            switch captured {
            case .success(let events): return events
            case .failure(let error) where error is CancellationError: return []
            case .failure(let error): throw error
            }
        }
        do {
            for try await update in runner.run(request) { updates.append(update) }
        } catch {
            XCTAssertFalse(updates.contains {
                if case .answer = $0 { return true }
                return false
            })
            if version == CodexActionPolicy.version {
                try assertClean()
            } else {
                XCTAssertFalse(files.fileExists(atPath: receipt.path))
                XCTAssertEqual(try files.contentsOfDirectory(atPath: runs.path), [])
            }
            throw error
        }
        try assertClean()
        return updates

        func assertClean() throws {
            let pid = try XCTUnwrap(pid_t(String(contentsOf: receipt, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
            XCTAssertTrue(kill(pid, 0) == -1 && errno == ESRCH)
            XCTAssertEqual(try files.contentsOfDirectory(atPath: runs.path), [])
        }
    }
}
