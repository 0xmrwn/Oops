import AppKit
import OopsCore
import SwiftUI

/// Show's settings: its shortcuts, what it records and writes the words with, and the walkthroughs. Opening them reads
/// what macOS allows and asks for nothing.
struct ShowPage: View {
    enum Detail: Hashable {
        case walkthroughs
        static var launchPreview: Self? { DebugFlags.settingsTab == "walkthroughs" ? .walkthroughs : nil }
    }

    static let listSymbol = "rectangle.stack"
    let store: ProviderStore
    var local = LocalModels.shared
    var library = ShowLibrary.shared
    @Binding var detail: Detail?
    /// A jump to another tab: Dictate's, for a speech model.
    let open: (SettingsTab) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            switch detail {
            case .walkthroughs:
                VStack(alignment: .leading, spacing: 20) {
                    DrillHeader(title: "Walkthroughs", parent: "Show", back: { detail = nil }) {
                        Image(systemName: Self.listSymbol).font(.system(size: 18, weight: .medium))
                    }
                    ShowWalkthroughsPage(library: library)
                }
                .drillPane(edge: 1, reduceMotion: reduceMotion)
            case nil:
                VStack(alignment: .leading, spacing: 20) {
                    ShowShortcutCard(access: library.access)
                    ShowRecordingCard(store: store, local: local, library: library) { open(.dictate) }
                    walkthroughs
                }
                .drillPane(edge: -1, reduceMotion: reduceMotion)
            }
        }
        .animation(SettingsMotion.drill(reduceMotion), value: detail)
        .task { await library.refresh() }
        // Files can have been taken out in Finder meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in library.changed() }
    }

    private var walkthroughs: some View {
        Button { detail = .walkthroughs } label: {
            SettingRow(symbol: Self.listSymbol, title: "Walkthroughs") {
                HStack(spacing: 10) {
                    if let all = library.walkthroughs {
                        Text(all.isEmpty ? "None" : "\(all.count) · " + library.totalBytes.formatted(.byteCount(style: .file)))
                            .fontWeight(.medium).secondaryText().monospacedDigit()
                    }
                    Chevron()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
        .settingsSurface()
    }
}

/// Show's shortcut, which is its switch (none, off), what macOS still has to allow, and the two chords it has while it
/// records.
private struct ShowShortcutCard: View {
    let access: any ShowAccessSource
    @State private var shortcutError: String?
    @State private var need: ShowNeed?

    private var isOn: Bool { ShortcutSettings.shared.shortcut(.show) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(symbol: SettingsTab.show.symbol, title: "Show") {
                HStack(spacing: 10) {
                    InfoTip("Show", "Records a display and your voice until you press the shortcut again, then copies a walkthrough you can paste to an agent on this Mac.")
                    ShortcutControl(title: "Show", action: .show, error: $shortcutError)
                }
            }
            if let shortcutError {
                ShortcutErrorLine(error: shortcutError, action: .show).padding(.bottom, 10)
            }
            if isOn {
                if let need, let words = Self.words(need) {
                    HStack {
                        Label(words.text, systemImage: words.symbol).font(.callout).secondaryText()
                        Spacer(minLength: 12)
                        Button(words.action) { Task { self.need = await access.request(need).need } }.buttonStyle(.settingsGlass)
                    }
                    .padding(.bottom, 10)
                }
                let free = ShowCommand.free(ShowCommand.allCases, taken: ShowCommand.taken)
                SettingRow(symbol: "mappin.and.ellipse", title: "Mark a moment") { ShowChord(chord: free[.mark]) }
                    .accessibilityElement(children: .combine)
                SettingRow(symbol: "trash", title: "Discard") { ShowChord(chord: free[.discard]) }
                    .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, -6)
        .settingsSurface()
        .animation(.easeOut(duration: 0.15), value: ShortcutSettings.shared.custom)
        .animation(.easeOut(duration: 0.15), value: need)
        .task(id: isOn) { await read() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await read() } }
    }

    private func read() async { need = isOn ? await access.current(doubted: false).need : nil }

    /// The microphone's own question comes with the first walkthrough, as macOS words it.
    private static func words(_ need: ShowNeed) -> (text: String, symbol: String, action: String)? {
        switch need {
        case .screen: ("Screen Recording is off", "rectangle.dashed.badge.record", "Open System Settings")
        case .microphone: nil
        case .microphoneSettings: ("Microphone access is off", "mic.slash", "Open System Settings")
        case .relaunch: (need.text, need.symbol, need.action)
        }
    }
}

/// A chord Show has only while it records. It isn't a field: it can't be changed.
private struct ShowChord: View {
    /// Nil when another shortcut has it.
    let chord: Shortcut?

    var body: some View {
        if let chord {
            HStack(spacing: 4) {
                ForEach(chord.keys, id: \.self) { key in
                    Text(key).font(.system(size: 15, weight: .medium)).frame(minWidth: 29, minHeight: 32)
                        .padding(.horizontal, key.count > 1 ? 6 : 0).keycapFill(cornerRadius: 6)
                }
            }
            .padding(.trailing, 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chord.spoken)
        } else {
            Text("From the menu").fontWeight(.medium).secondaryText().help("Another of your shortcuts uses these keys")
        }
    }
}

/// What is recorded, with which microphone, and what writes the words.
private struct ShowRecordingCard: View {
    let store: ProviderStore
    let local: LocalModels
    let library: ShowLibrary
    let openDictate: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SettingRow(symbol: "display", title: "Screen") {
                HStack(spacing: 10) {
                    InfoTip("Screen", "The whole display is recorded, with any notification or window that appears on it. Oops’s own capsule is left out. "
                        + "Where your pointer went is saved too, but not the names of your apps and windows, nor what you type.")
                    Text("The display you’re pointing at").fontWeight(.medium).secondaryText()
                }
            }
            SettingRow(symbol: "mic", title: "Microphone") { Text("Same as Dictate").fontWeight(.medium).secondaryText() }
            SettingRow(symbol: "text.quote", title: "Transcript") {
                HStack(spacing: 10) {
                    InfoTip("Transcript", "Your words are written by a speech model on this Mac, even if Dictate uses one online. Nothing you record is sent anywhere.")
                    model
                }
            }
        }
        .padding(.vertical, -6)
        .settingsSurface()
        .task { await local.refresh() }
    }

    @ViewBuilder private var model: some View {
        let installed = local.installed
        if let used = store.narrator(local, chosen: library.model) {
            if installed.count == 1 {
                Text(used.name).fontWeight(.medium).secondaryText()
            } else {
                GlassMenu(title: "Transcript", choices: installed.map { ($0.id, $0.name) },
                          selection: Binding(get: { used.id }, set: { library.setModel($0) }))
            }
        } else {
            Button("Choose a speech model", action: openDictate).buttonStyle(.settingsGlass).controlSize(.large)
        }
    }
}
