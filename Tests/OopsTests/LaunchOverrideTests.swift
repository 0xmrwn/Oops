import Foundation
@testable import Oops
import OopsCore
import Testing

/// A test launch passes providers, models or shortcuts as launch arguments: the run uses them, and the settings it
/// shares with the installed Oops keep what they held.
@MainActor struct LaunchOverrideTests {
    private let bench = Provider(id: "m3-bench", kind: .api(preset: nil), name: "M3 Bench", baseURL: "http://127.0.0.1:8080/v1")

    @Test func `provider and model arguments are used but never saved`() throws {
        let suite = "oops-launch-overrides-" + UUID().uuidString
        let saved = try #require(UserDefaults(suiteName: suite))
        defer { saved.removePersistentDomain(forName: suite) }
        _ = store(saved)
        let before = values(suite)
        #expect(before["providers"] != nil)

        let choice = ModelSelection.Choice(providerID: bench.id, modelID: "qwen")
        let launch = try #require(LaunchDefaults(suite: suite, arguments: [
            "providers": JSONEncoder().encode([bench]), "modelSelection": JSONEncoder().encode(ModelSelection(choice: choice)),
        ]))
        let run = store(launch)
        #expect(run.providers.first?.id == bench.id)
        run.select(choice)
        run.chooseDictateLanguage("fr")
        #expect(values(suite) == before)
    }

    @Test func `without arguments, the same changes are saved`() throws {
        let suite = "oops-launch-overrides-" + UUID().uuidString
        let saved = try #require(UserDefaults(suiteName: suite))
        defer { saved.removePersistentDomain(forName: suite) }
        let run = store(saved)
        let before = values(suite)
        run.chooseDictateLanguage("fr")
        #expect(values(suite) != before)
    }

    @Test func `a shortcut argument keeps the saved shortcut, and the others still save`() throws {
        let suite = "oops-launch-overrides-" + UUID().uuidString
        let saved = try #require(UserDefaults(suiteName: suite))
        defer { saved.removePersistentDomain(forName: suite) }
        let real = Shortcut(keyCode: 2, modifiers: Shortcut.hyper), test = Shortcut(keyCode: 3, modifiers: Shortcut.hyper)
        let dictate = Shortcut(keyCode: 4, modifiers: Shortcut.hyper)
        saved.set(try JSONEncoder().encode(real), forKey: "Shortcut.correct")

        let launch = try #require(LaunchDefaults(suite: suite, arguments: ["Shortcut.correct": JSONEncoder().encode(test)]))
        ShortcutSettings.persist([.correct: test, .dictate: dictate], off: [], in: launch)
        #expect(shortcut("Shortcut.correct", in: saved) == real)
        #expect(shortcut("Shortcut.dictate", in: saved) == dictate)
    }

    private func shortcut(_ key: String, in defaults: UserDefaults) -> Shortcut? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    }

    private func store(_ defaults: UserDefaults) -> ProviderStore {
        ProviderStore(chatGPT: ChatGPTAuth(store: NoChatGPTCredentials(), openBrowser: { _ in }), preview: false, defaults: defaults,
                      writeKey: { _, _ in }, readKey: { _ in "" })
    }

    /// What the settings hold on disk for providers and models, launch arguments aside.
    private func values(_ suite: String) -> [String: Data] {
        let domain = UserDefaults(suiteName: suite)?.persistentDomain(forName: suite) ?? [:]
        return domain.filter { FeatureModels.savedKeys.contains($0.key) }.compactMapValues { $0 as? Data }
    }
}

/// Defaults as a launch with arguments reads them, without setting this process's own argument domain, which tests
/// running alongside would read too.
private final class LaunchDefaults: UserDefaults {
    private nonisolated(unsafe) let arguments: [String: Any]

    init?(suite: String, arguments: [String: Any]) {
        self.arguments = arguments
        super.init(suiteName: suite)
    }

    override func object(forKey key: String) -> Any? { arguments[key] ?? super.object(forKey: key) }
    override func data(forKey key: String) -> Data? { arguments[key] as? Data ?? super.data(forKey: key) }
    override func volatileDomain(forName name: String) -> [String: Any] {
        name == UserDefaults.argumentDomain ? arguments : super.volatileDomain(forName: name)
    }
}
