import AppKit
import OopsCore
import SwiftUI

/// Show → Walkthroughs: how long they are kept and in how much room, then each of them, newest first. None says what was
/// said or shown in it.
struct ShowWalkthroughsPage: View {
    let library: ShowLibrary
    @State private var deleting: ShowStoredSession?
    @State private var exporting: ShowStoredSession?
    @State private var choosingFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            retention
            if let error = library.error {
                Label(error, systemImage: "exclamationmark.triangle").font(.callout).secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
            if library.isUnreadable {
                HStack {
                    Label("The walkthroughs can’t be read", systemImage: "exclamationmark.triangle").font(.callout).secondaryText()
                    Spacer(minLength: 12)
                    Button("Try again") { Task { await library.refresh() } }.buttonStyle(.settingsGlass)
                }
            }
            if let all = library.walkthroughs {
                if all.isEmpty {
                    Text("No walkthroughs yet").secondaryText().frame(maxWidth: .infinity).settingsSurface()
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(all.enumerated()), id: \.element.id) { index, walkthrough in
                            if index > 0 { SettingsDivider() }
                            ShowWalkthroughRow(walkthrough: walkthrough, library: library, export: { exporting = walkthrough; choosingFolder = true },
                                               delete: { deleting = walkthrough })
                        }
                    }
                    .padding(.vertical, -6)
                    .settingsSurface()
                }
            }
        }
        // A folder is chosen, not a name: the copy goes beside whatever is there, and never over it.
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            guard let walkthrough = exporting, case .success(let folder) = result else { return }
            let name = ShowWalkthroughWords.exportName(walkthrough.session.startedAtMs)
            Task { if let copy = await library.export(walkthrough.id, named: name, to: folder) { Self.reveal(copy) } }
        }
        .fileDialogConfirmationLabel("Export")
        .fileDialogDefaultDirectory(DebugFlags.showFolder?.deletingLastPathComponent())
        .fileDialogMessage("Choose where to put the copy. Oops never changes or deletes it.")
        .confirmationDialog("Delete this walkthrough?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { walkthrough in
            Button("Delete", role: .destructive) { Task { await library.delete(walkthrough.id) } }
        } message: { walkthrough in
            Text("The one from \(ShowWalkthroughWords(walkthrough, library.retention).title), with its video, pictures and words. This can’t be undone.")
        }
    }

    /// Finder comes to the front, except in a run that has to stay behind.
    static func reveal(_ folder: URL) {
        if !DebugFlags.settingsBehind { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
    }

    private var retention: some View {
        VStack(spacing: 0) {
            SettingRow(symbol: "film", title: "Keep videos for") {
                GlassMenu(title: "Keep videos for", choices: Self.days(ShowRetention.mediaDays), selection: choice(\.mediaDays))
            }
            SettingRow(symbol: "photo.on.rectangle", title: "Keep pictures and words for") {
                GlassMenu(title: "Keep pictures and words for", choices: Self.days(ShowRetention.packageDays), selection: choice(\.packageDays))
            }
            SettingRow(symbol: "internaldrive", title: "Use up to") {
                HStack(spacing: 10) {
                    InfoTip("Use up to", "Past this, or when the disk is nearly full, the oldest go first, before their time. The ones you keep are never deleted, and don’t count.")
                    if library.usedBytes > 0 {
                        Text(library.usedBytes.formatted(.byteCount(style: .file)) + " used").fontWeight(.medium).secondaryText().monospacedDigit()
                    }
                    GlassMenu(title: "Use up to", choices: ShowRetention.gigabytes.map { ($0, "\($0) GB") }, selection: choice(\.gigabytes))
                }
            }
        }
        .padding(.vertical, -6)
        .settingsSurface()
    }

    private static func days(_ choices: [Int]) -> [(value: Int, label: String)] { choices.map { ($0, $0 == 1 ? "1 day" : "\($0) days") } }

    private func choice(_ value: WritableKeyPath<ShowRetention, Int>) -> Binding<Int> {
        Binding(get: { library.retention[keyPath: value] }, set: {
            var retention = library.retention
            retention[keyPath: value] = $0
            library.setRetention(retention)
        })
    }
}

/// One walkthrough: when, how long, how many marks, its size and what is left of it until when, then what can be done.
private struct ShowWalkthroughRow: View {
    let walkthrough: ShowStoredSession
    let library: ShowLibrary
    let export: () -> Void
    let delete: () -> Void
    @State private var copied = false

    var body: some View {
        let words = ShowWalkthroughWords(walkthrough, library.retention)
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(words.title).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                    if let shortfall = words.shortfall {
                        Label(shortfall, systemImage: "exclamationmark.triangle").font(.callout).secondaryText().lineLimit(1)
                    }
                }
                Text(words.details).font(.callout).secondaryText().monospacedDigit().lineLimit(1).truncationMode(.tail).help(words.details)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                icon(copied ? "checkmark" : "doc.on.doc", help: "Copy for an agent on this Mac", label: "Copy walkthrough, \(words.title)") { copy() }
                icon(walkthrough.isKept ? "pin.fill" : "pin", help: walkthrough.isKept ? "Stop keeping" : "Keep until you delete it",
                     label: (walkthrough.isKept ? "Stop keeping walkthrough, " : "Keep walkthrough, ") + words.title) {
                    Task { await library.setKept(walkthrough.id, !walkthrough.isKept) }
                }
                icon("folder", help: "Reveal in Finder", label: "Reveal walkthrough in Finder, \(words.title)") {
                    Task { if let folder = await library.folder(walkthrough.id) { ShowWalkthroughsPage.reveal(folder) } }
                }
                Menu {
                    Button(action: export) { Label("Export…", systemImage: "square.and.arrow.up") }
                    Divider()
                    Button(role: .destructive, action: delete) { Label("Delete…", systemImage: "trash") }
                } label: { glyph("ellipsis") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .help("More").accessibilityLabel("More for walkthrough, \(words.title)")
            }
            .disabled(library.busy.contains(walkthrough.id))
        }
        .padding(.vertical, 10)
    }

    private func icon(_ symbol: String, help: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { glyph(symbol) }.buttonStyle(.plain).help(help).accessibilityLabel(label)
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).secondaryText().frame(width: 24, height: 24).contentShape(Rectangle())
    }

    private func copy() {
        Task {
            guard await library.copy(walkthrough.id) else { return }
            copied = true
            try? await Task.sleep(for: .seconds(1))
            copied = false
        }
    }
}

/// What a walkthrough's row says.
struct ShowWalkthroughWords {
    let title: String
    let details: String
    /// What it should have and lacks.
    let shortfall: String?

    init(_ walkthrough: ShowStoredSession, _ retention: ShowRetention, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) {
        let session = walkthrough.session, dates = DateFormatter()
        dates.calendar = calendar; dates.timeZone = calendar.timeZone; dates.locale = locale
        dates.dateStyle = .medium; dates.timeStyle = .short; dates.doesRelativeDateFormatting = true
        title = dates.string(from: Date(timeIntervalSince1970: Double(session.startedAtMs) / 1_000))
        let length = Duration.seconds((session.durationMs + 500) / 1_000)
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated).locale(locale))
        let marks = session.marks.count == 1 ? "1 mark" : "\(session.marks.count) marks"
        func until(_ end: Date) -> String {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: end)).day ?? 0
            var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            switch days {
            case ...0: style = style.hour().minute()
            case 1: return "tomorrow"
            case 2...6: style = style.weekday(.wide)
            default: style = style.day().month(.abbreviated)
            }
            return end.formatted(style)
        }
        let left = switch walkthrough.expiry(retention, now: Int(now.timeIntervalSince1970 * 1_000)) {
        case .kept: walkthrough.hasVideo ? "Kept" : "Kept without video"
        case .video(let end): "Video until " + until(end)
        case .package(let end): (session.speech != .transcribed ? "Pictures" : session.frames.isEmpty ? "Words" : "Pictures and words") + " until " + until(end)
        case .due: "Being deleted"
        }
        details = [length, marks, walkthrough.bytes.formatted(.byteCount(style: .file).locale(locale)), left].joined(separator: " · ")
        shortfall = switch session.shortfall {
        case .transcript: "No transcript"
        case .voice: "Some voice missing"
        case .pictures: "Some pictures missing"
        case nil: nil
        }
    }

    /// "Walkthrough 2026-12-30 14.45", which sorts by date and suits any disk.
    static func exportName(_ startedAtMs: Int, timeZone: TimeZone = .current) -> String {
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX"); dates.timeZone = timeZone; dates.dateFormat = "yyyy-MM-dd HH.mm"
        return "Walkthrough " + dates.string(from: Date(timeIntervalSince1970: Double(startedAtMs) / 1_000))
    }
}
