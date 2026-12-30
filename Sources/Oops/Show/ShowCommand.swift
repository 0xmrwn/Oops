import Carbon
import OopsCore

/// What the keyboard can do while Show is at work, beside the shortcut that starts and stops it. These chords are
/// Oops's only for that long: the rest of the time they reach the app in front.
enum ShowCommand: String, CaseIterable, Sendable {
    /// Numbers the moment and the place under the pointer.
    case mark
    /// Throws the walkthrough away.
    case discard

    /// What its chord does, for the message that refuses it to another shortcut.
    var use: String {
        switch self {
        case .mark: "marks a moment"
        case .discard: "discards a recording"
        }
    }
}

@MainActor extension ShowCommand {
    /// ⌥S and ⌥⇧⌫, beside ⌥⇧S. Escape stays with the app being shown.
    var chord: Shortcut {
        switch self {
        case .mark: Shortcut(keyCode: Self.key, modifiers: UInt32(optionKey))
        case .discard: Shortcut(keyCode: UInt32(kVK_Delete), modifiers: UInt32(optionKey | shiftKey))
        }
    }

    /// The S key, or on a layout that types none (Cyrillic, Greek) the key it is on a US keyboard, as macOS does for its
    /// own shortcuts: a change of layout never leaves a recording without its keys.
    private static var key: UInt32 { KeyboardLayout.keyCode(for: "s") ?? UInt32(kVK_ANSI_S) }

    /// ⌥⇧S for Show itself, unless one of `others` already has it.
    static func defaultToggle(_ others: [ShortcutSettings.Action: Shortcut]) -> Shortcut? {
        let chord = Shortcut(keyCode: key, modifiers: UInt32(optionKey | shiftKey))
        return others.contains { $0.key != .show && $0.value == chord } ? nil : chord
    }

    /// The command that `shortcut` would take the place of, while Show is on.
    static func clash(_ shortcut: Shortcut, showOn: Bool) -> ShowCommand? {
        showOn ? allCases.first { $0.chord == shortcut } : nil
    }

    /// The commands whose chords are free: one a person had already given to something else stays theirs, and the
    /// command is still in the menu.
    static func free(_ commands: [ShowCommand], taken: [Shortcut]) -> [ShowCommand: Shortcut] {
        commands.reduce(into: [:]) { free, command in
            if !taken.contains(command.chord) { free[command] = command.chord }
        }
    }

    /// The chords every other shortcut has now.
    static var taken: [Shortcut] { ShortcutSettings.Action.available.compactMap(ShortcutSettings.shared.shortcut) }
}
