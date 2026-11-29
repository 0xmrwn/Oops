#if DEBUG
import Foundation
import SwiftUI

/// The stats pages for `SettingsSnapshots`: generated use of all three features, and of Fix alone read back
/// from a file, as a Mac that has only ever fixed would show it.
extension SettingsSnapshots {
    static func statsPages(in folder: URL) -> [(String, () -> AnyView)] {
        let all = Stats(file: folder.appendingPathComponent("none.jsonl"), preview: true)
        let file = folder.appendingPathComponent("Stats/corrections.jsonl")
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let lines = Stats.sample().compactMap { try? encoder.encode($0) }
        try? Data(lines.joined(separator: Data([10]))).write(to: file)
        let fixOnly = Stats(file: file)
        return [
            ("stats-header", { AnyView(header(all)) }),
            ("stats-card", { AnyView(StatsCard(stats: all) {}) }),
            ("stats-page", { AnyView(StatsPage(stats: all)) }),
            ("stats-page-all", { AnyView(StatsPage(stats: all, range: .all)) }),
            ("stats-page-week", { AnyView(StatsPage(stats: all, range: .week)) }),
            ("stats-page-fix-only", { AnyView(StatsPage(stats: fixOnly)) }),
        ]
    }

    /// Settings' header as it lays out the tally, with the eyes at their size on the right.
    private static func header(_ stats: Stats) -> some View {
        HStack(spacing: 14) {
            if let icon = AppIcon.image(dark: false) { Image(nsImage: icon).resizable().frame(width: 56, height: 56) }
            VStack(alignment: .leading, spacing: 2) {
                Text("Oops").font(.system(size: 26, weight: .semibold))
                Text(stats.tally ?? "").font(.callout).secondaryText().monospacedDigit()
            }
            Spacer(minLength: 0)
            WatchingEyes(model: SpareSpaceModel(), height: 34, visible: true)
        }
    }
}
#endif
