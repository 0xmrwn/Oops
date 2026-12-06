import Foundation

/// What a copy of the text from just before an edit through it shows, when Gecko's value may not show
/// an empty paragraph there.
public enum GapCopy: Equatable, Sendable {
    /// The copy is the span: nothing hides before the edit.
    case matches
    /// The same text with other breaks or spaces between: an empty line the value doesn't show.
    case otherBreaks
    /// Other text, or nothing: the editor's own selection isn't the span Oops set (a shadow root or a
    /// frame in Gecko), so its copy says nothing about the gap.
    case unverified

    public static func read(_ copied: String?, expected: String) -> GapCopy {
        guard let copied else { return .unverified }
        if sameText(copied, expected) { return .matches }
        // Only the whitespace between the text before the edit and the edit may differ.
        func split(_ text: String) -> (anchor: String, edit: String) {
            let anchor = text.prefix { !$0.isWhitespace }
            return (String(anchor), String(text[anchor.endIndex...].drop { $0.isWhitespace }))
        }
        let (got, want) = (split(copied), split(expected))
        return !got.anchor.isEmpty && sameText(got.anchor, want.anchor) && sameText(got.edit, want.edit) ? .otherBreaks : .unverified
    }
}

/// Gecko reports every text field's value as settable, read-only or not: its read-only state reaches
/// no Accessibility attribute. Its Edit menu does show it, as it follows focus and selection: Cut is
/// off for selected text in a field that takes no edits.
public enum GeckoEditMenu {
    /// The Cut item among a menu's items, found by its ⌘X shortcut rather than its localized title.
    /// A modifiers value of 0 is ⌘ alone.
    public static func cutIndex(_ items: [(key: String?, modifiers: Int?)]) -> Int? {
        commandIndex(items, key: "X")
    }

    public static func commandIndex(_ items: [(key: String?, modifiers: Int?)], key: String) -> Int? {
        items.firstIndex { $0.key?.uppercased() == key && ($0.modifiers ?? 0) == 0 }
    }

    public enum Editability: Equatable, Sendable {
        case editable, readOnly, unknown
    }

    public static func zenEditability(opened: Bool, closed: Bool, sameTarget: Bool, enabled: Bool?, hasSelection: Bool) -> Editability {
        guard opened, closed, sameTarget, let enabled else { return .unknown }
        if enabled { return .editable }
        // Disabled Paste can also mean the clipboard holds nothing the editor can paste.
        return hasSelection ? .readOnly : .unknown
    }

    /// Whether the field takes no edits: text is selected in it and Cut is off. Without a selection
    /// Cut is off in any field, so it says nothing.
    public static func readOnly(cutEnabled: Bool?, selectedLength: Int) -> Bool {
        selectedLength > 0 && cutEnabled == false
    }
}
