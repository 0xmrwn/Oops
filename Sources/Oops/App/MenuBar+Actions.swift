import AppKit
import OopsCore

/// Actions' section of the menu, while Actions has a shortcut (its switch): Choose an action, which opens the wheel, and Restore last action, which puts back what the last action replaced while it can still be undone.
extension MenuBar {
    private enum Tag { static let separator = 0xAC71, header = 0xAC72, choose = 0xAC73, restore = 0xAC74 }

    func installActionsItems(in menu: NSMenu) {
        let choose = NSMenuItem(title: "Choose an action", action: #selector(chooseAnAction), keyEquivalent: "")
        choose.image = Self.symbol(ShortcutSettings.Action.actions.symbol)
        let restore = NSMenuItem(title: "Restore last action", action: #selector(restoreAction), keyEquivalent: "")
        restore.image = Self.symbol("arrow.uturn.backward")
        for (item, tag) in [(NSMenuItem.separator(), Tag.separator), (.sectionHeader(title: "Actions"), Tag.header),
                            (choose, Tag.choose), (restore, Tag.restore)] {
            item.tag = tag
            menu.addItem(item)
        }
    }

    /// Shows the section while Actions is on, and says whether it is.
    @discardableResult func updateActionsItems() -> Bool {
        let on = ShortcutSettings.shared.shortcut(.actions) != nil
        for tag in [Tag.separator, Tag.header, Tag.choose, Tag.restore] { statusItem.menu?.item(withTag: tag)?.isHidden = !on }
        if let choose = statusItem.menu?.item(withTag: Tag.choose) { showChord(.actions, on: choose) }
        return on
    }

    /// Before the Actions session exists nothing has run, so there is nothing to restore.
    var canRestoreAction: Bool { actions()?.canRestore == true }

    // Lets the menu close, and focus return to the draft, before the wheel looks for the caret.
    @objc func chooseAnAction() { Task { await Task.yield(); chooseAction() } }

    // Lets the menu close before the restore reads the field. What an agent run wrote goes back through the run, which
    // keeps its record while the drop changes hands.
    @objc func restoreAction() {
        Task {
            await Task.yield()
            guard let actions = actions() else { return }
            if actions.agent.kept != nil { actions.agent.restore() } else { actions.restore() }
        }
    }
}
