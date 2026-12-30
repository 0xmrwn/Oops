import Foundation

/// Settings' tabs, in tab-bar order; ⌘1…n select them in this order. Providers is a page inside General.
public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general = "General", fix = "Fix", dictate = "Dictate", actions = "Actions", show = "Show"
    public var id: Self { self }

    /// The tab a `-SettingsPreviewTab` name opens on: a tab's own name, or a page inside one (`provider`,
    /// `providers` and `apps` are General's). A name nothing knows opens General.
    public static func launch(_ name: String?) -> Self {
        switch name?.lowercased() {
        case "fix", "try", "customize", "advanced": .fix
        case "dictate", "dictation", "history": .dictate
        case "actions": .actions
        case "show", "walkthroughs": .show
        default: .general
        }
    }

    /// Where `tab` slides from, relative to the one shown: -1 from the left, 0 shown, 1 from the right.
    public static func side(of tab: Self, shown: Self) -> Int {
        ((allCases.firstIndex(of: tab) ?? 0) - (allCases.firstIndex(of: shown) ?? 0)).signum()
    }
}
