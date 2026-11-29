import ApplicationServices
import Foundation
@testable import Oops
import OopsCore
import Testing

/// The stats rows Actions hands over: one per run as it ended, and one more when its draft is put back.
@MainActor struct ActionStatsSessionTests {
    @Test func `a written run counts as applied with its action, choice, model and words, and a restore adds a row`() async throws {
        let fixture = try Fixture(reply: #"{"text":"Bonjour à tous"}"#)
        fixture.read = { try snapshot("Hello everyone, how are you") }
        let translate = try #require(ActionLibrary.starters.action(at: .right))
        #expect(await fixture.session.run(.saved(translate, value: "French"))?.value == .written)
        let row = try #require(fixture.rows.first)
        #expect(row.outcome == .applied)
        #expect(row.actionID == translate.id && row.name == "Translate" && row.place == .right && row.choice == "French")
        #expect(!row.agent && row.model != nil && row.app == "Fixture")
        #expect(row.wordsIn == 5 && row.wordsOut == 3)
        #expect(row.seconds != nil)

        #expect(await fixture.session.restore()?.value == .restored)
        #expect(fixture.rows.map(\.outcome) == [.applied, .restored])
        #expect(fixture.rows[1].actionID == translate.id && fixture.rows[1].model == row.model && fixture.rows[1].seconds == nil)
    }

    @Test func `failed and cancelled runs count as such, and Try runs not at all`() async throws {
        let failing = try Fixture(providers: false)
        _ = await failing.session.run(.typed("x"))?.value
        #expect(failing.rows.map(\.outcome) == [.failed])
        #expect(failing.rows.first?.name.isEmpty == true && failing.rows.first?.actionID == nil)

        let cancelled = try Fixture(reply: #"{"text":"new"}"#)
        cancelled.read = { throw CancellationError() }
        _ = await cancelled.session.run(.typed("x"))?.value
        #expect(cancelled.rows.map(\.outcome) == [.cancelled])

        let inTry = try Fixture(reply: #"{"text":"new"}"#)
        _ = await inTry.session.run(.typed("x"), inTry: true)?.value
        #expect(inTry.rows.isEmpty)
    }

    @Test func `nothing typed reaches the file: not a typed instruction, not a value typed at a choice ring`() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oops-action-typed-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let stats = Stats(file: root.appendingPathComponent("corrections.jsonl"))
        let fixture = try Fixture(reply: #"{"text":"Done"}"#)
        fixture.session.counted = { stats.record($0) }
        fixture.read = { try snapshot("Some draft") }
        let translate = try #require(ActionLibrary.starters.action(at: .right))
        #expect(await fixture.session.run(.typed("make it sound like a pirate"))?.value == .written)
        #expect(await fixture.session.run(.saved(translate, value: "Klingon please"))?.value == .written)
        #expect(await fixture.session.run(.saved(translate, value: "Spanish"))?.value == .written)
        let file = try String(contentsOf: root.appendingPathComponent("actions.jsonl"), encoding: .utf8)
        #expect(!file.contains("pirate") && !file.contains("Klingon"))
        #expect(stats.actions.map(\.name) == ["", "Translate", "Translate"])
        #expect(stats.actions.map(\.choice) == [nil, nil, "Spanish"])
        let summary = StatsSummary(events: [], dictations: [], actions: stats.actions, range: .all)
        #expect(Set(summary.actionRows.map(\.name)) == ["Typed", "Translate"])
    }

    @Test func `an agent run counts as an agent's`() async throws {
        let fixture = try Fixture()
        let top = try #require(ActionLibrary.starters.action(at: .up))
        fixture.library.update(top.id) { $0.runsWith = .init(kind: .agent) }
        let agent = try #require(fixture.library.library.action(at: .up))
        _ = await fixture.session.run(.saved(agent, value: nil))?.value
        #expect(fixture.rows.map(\.outcome) == [.failed])
        #expect(fixture.rows.first?.agent == true && fixture.rows.first?.place == .up)
    }

    @MainActor private final class Fixture {
        let session: ActionSession
        let library: ActionLibraryModel
        var rows: [Stats.ActionRun] = []
        let box = ReadBox()
        var read: @MainActor () throws -> EditorSnapshot {
            get { box.read }
            set { box.read = newValue }
        }
        private let suite = "oops-action-stats-" + UUID().uuidString

        init(providers: Bool = true, reply: String? = nil) throws {
            let defaults = try #require(UserDefaults(suiteName: suite))
            let local = Provider(id: "local", kind: .api(preset: nil), name: "Local fixture", baseURL: "http://127.0.0.1:1/v1", shownModels: ["m"])
            defaults.set(try JSONEncoder().encode(providers ? [local] : []), forKey: "providers")
            defaults.set(try JSONEncoder().encode(providers ? ModelSelection(choice: .init(providerID: "local", modelID: "m")) : ModelSelection()),
                         forKey: "modelSelection")
            let store = ProviderStore(chatGPT: ChatGPTAuth(store: NoCredentials(), openBrowser: { _ in }), preview: false, defaults: defaults,
                                      writeKey: { _, _ in }, readKey: { _ in "synthetic-key" }, makeBackend: { _, _, _ in Reply(text: reply) })
            library = ActionLibraryModel(store: ActionStore(defaults: defaults))
            let box = box
            session = ActionSession(editor: EditorAccess(), providers: store, drop: Drop(), library: library,
                                    capture: { try box.read() }, locate: { nil })
            session.editing.write = { _, snapshot, _ in snapshot }
            session.editing.restore = { snapshot, _, _ in snapshot }
            session.counted = { [weak self] in self?.rows.append($0) }
        }

        deinit { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
    }
}

private func snapshot(_ text: String) throws -> EditorSnapshot {
    EditorSnapshot(element: AXUIElementCreateSystemWide(), pid: 1, hostPID: nil, appName: "Fixture", bundleID: nil, owner: "Fixture",
                   appVersion: nil, role: "AXTextArea", subrole: nil,
                   transaction: try TextTransaction(value: text, selection: NSRange(location: 0, length: 0)), geometry: .init(element: nil))
}

/// What the session reads the draft with.
@MainActor private final class ReadBox {
    var read: @MainActor () throws -> EditorSnapshot = { throw CancellationError() }
}

@MainActor private final class Drop: ActionDrop {
    var controls = ActionDropControls()
    var canCancel = true, canRestore = false
    func claim(busy: @escaping () -> Bool) -> Bool { true }
    func show(_ state: ActionDropState, geometry: CapsulePlacement.Geometry?, element: AXUIElement?) {}
    func leave() {}
}

private struct Reply: CorrectionBackend {
    let text: String?
    func complete(_ input: String, instructions: String, deadline: Duration) async throws -> String {
        guard let text else { throw CancellationError() }
        return text
    }
}

private final class NoCredentials: ChatGPTStore, Sendable {
    func readProfile() throws -> ChatGPTProfile? { nil }
    func readCredentials() throws -> ChatGPTCredentials? { nil }
    func writeProfile(_ profile: ChatGPTProfile) throws {}
    func writeCredentials(_ credentials: ChatGPTCredentials) throws {}
    func deleteCredentials() throws {}
}
