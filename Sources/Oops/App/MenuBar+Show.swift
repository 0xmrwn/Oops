import AppKit
import OopsCore

/// Show's section of the menu, while Show has a shortcut: everything its keys and its capsule do, for when neither can be
/// used.
extension MenuBar {
    private enum Tag { static let separator = 0x5401, header = 0x5402, toggle = 0x5403, mark = 0x5404, discard = 0x5405, allow = 0x5406, copy = 0x5407, all = 0x5408 }

    func installShowItems(in menu: NSMenu) {
        guard ShortcutSettings.Action.available.contains(.show) else { return }
        let toggle = NSMenuItem(title: "", action: #selector(toggleShow), keyEquivalent: "")
        let mark = NSMenuItem(title: "Mark this moment", action: #selector(markShow), keyEquivalent: "")
        let discard = NSMenuItem(title: "Discard walkthrough", action: #selector(discardShow), keyEquivalent: "")
        let allow = NSMenuItem(title: "", action: #selector(allowShow), keyEquivalent: "")
        let copy = NSMenuItem(title: "Copy walkthrough again", action: #selector(copyShow), keyEquivalent: "")
        copy.toolTip = "Works for an agent that can read files on this Mac"
        copy.image = Self.symbol("doc.on.doc")
        let all = NSMenuItem(title: "All walkthroughs…", action: #selector(showWalkthroughs), keyEquivalent: "")
        all.image = Self.symbol(ShowPage.listSymbol)
        mark.image = Self.symbol("mappin.and.ellipse")
        discard.image = Self.symbol("trash")
        for (item, tag) in [(NSMenuItem.separator(), Tag.separator), (.sectionHeader(title: "Show"), Tag.header), (allow, Tag.allow),
                            (toggle, Tag.toggle), (mark, Tag.mark), (discard, Tag.discard), (copy, Tag.copy), (all, Tag.all)] {
            item.tag = tag
            menu.addItem(item)
        }
    }

    /// Shows what can be done now, and says whether Show is on.
    @discardableResult func updateShowItems() -> Bool {
        guard let menu = statusItem.menu, let toggle = menu.item(withTag: Tag.toggle) else { return false }
        let show = show(), phase = show?.take.phase ?? .idle, on = show != nil && ShortcutSettings.shared.shortcut(.show) != nil
        for tag in [Tag.separator, Tag.header, Tag.toggle, Tag.all] { menu.item(withTag: tag)?.isHidden = !on }
        toggle.title = switch phase {
        case .recording: "Finish walkthrough"
        case .finalizing: "Preparing walkthrough"
        case .starting: "Cancel walkthrough"
        default: "Record a walkthrough"
        }
        toggle.image = Self.symbol(phase == .recording ? "stop.circle" : ShortcutSettings.Action.show.symbol)
        toggle.representedObject = show?.offer
        showChord(.show, on: toggle)
        let free = ShowCommand.free(ShowCommand.allCases, taken: ShowCommand.taken)
        for (tag, command, shown) in [(Tag.mark, ShowCommand.mark, phase == .recording),
                                      (Tag.discard, .discard, [.recording, .finalizing].contains(phase))] {
            guard let item = menu.item(withTag: tag) else { continue }
            let chord = free[command]?.keyEquivalent
            item.isHidden = !on || !shown
            item.keyEquivalent = chord?.key ?? ""
            item.keyEquivalentModifierMask = chord?.modifiers ?? []
        }
        menu.item(withTag: Tag.copy)?.isHidden = !on || show?.canCopyAgain != true
        if let allow = menu.item(withTag: Tag.allow) {
            if case .permission(let need) = phase, on { allow.title = need.action + (need.opens ? "…" : ""); allow.image = Self.symbol(need.symbol); allow.isHidden = false }
            else { allow.isHidden = true }
        }
        if #available(macOS 27, *) {
            for tag in [Tag.toggle, Tag.mark, Tag.discard, Tag.allow, Tag.copy, Tag.all] { menu.item(withTag: tag)?.preferredImageVisibility = .visible }
        }
        return on
    }

    /// Whether Finish can be chosen, or a walkthrough started: not while the last one is being written.
    var canToggleShow: Bool { show()?.take.phase != .finalizing }

    // Each lets the menu close first, so the menu itself isn't what is recorded or marked.
    @objc func toggleShow(_ item: NSMenuItem) {
        guard let offer = item.representedObject as? ShowOffer else { return }
        Task { await Task.yield(); show()?.accept(offer) }
    }

    @objc private func markShow() { Task { await Task.yield(); show()?.mark() } }
    @objc private func discardShow() { show()?.discard() }
    @objc private func copyShow() { show()?.copyAgain() }
    @objc private func showWalkthroughs() {
        ShowLibrary.shared.wantsPage = true
        openSettings()
    }

    @objc private func allowShow() { Task { await Task.yield(); show()?.allow() } }
}

private extension ShowNeed {
    /// Leads to a prompt or a settings list, rather than doing the thing itself.
    var opens: Bool { self != .relaunch }
}
