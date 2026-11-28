import AppKit
import OopsCore

/// Actions' section of the menu: while Actions has a shortcut (its switch), Restore last action, which puts back
/// what the last action replaced while its result can still be undone.
extension MenuBar {
    private enum Tag { static let separator = 0xAC71, header = 0xAC72, restore = 0xAC73 }

    func installActionsItems(in menu: NSMenu) {
        let restore = NSMenuItem(title: "Restore last action", action: #selector(restoreAction), keyEquivalent: "")
        restore.image = Self.symbol("arrow.uturn.backward")
        for (item, tag) in [(NSMenuItem.separator(), Tag.separator), (.sectionHeader(title: "Actions"), Tag.header), (restore, Tag.restore)] {
            item.tag = tag
            menu.addItem(item)
        }
    }

    /// Shows the section while Actions is on, and says whether it is.
    @discardableResult func updateActionsItems() -> Bool {
        let on = ShortcutSettings.shared.shortcut(.actions) != nil
        for tag in [Tag.separator, Tag.header, Tag.restore] { statusItem.menu?.item(withTag: tag)?.isHidden = !on }
        return on
    }

    /// Before the Actions session exists nothing has run, so there is nothing to restore.
    var canRestoreAction: Bool { actions()?.canRestore == true }

    // Lets the menu close before the restore reads the field.
    @objc func restoreAction() { Task { await Task.yield(); _ = actions()?.restore() } }
}
