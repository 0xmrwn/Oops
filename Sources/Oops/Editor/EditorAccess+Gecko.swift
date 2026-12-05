import AppKit
import ApplicationServices
import OopsCore

/// Gecko (Firefox, Zen) starts its accessibility on the first request that reaches a window, and
/// only follows focus that moves after it: a field focused before then reads as the whole page, with
/// no selection, until focus moves again. So each Gecko process is asked once, the first time it
/// comes to the front (once it has a window), usually before the person has focused a field in it.
extension EditorAccess {
    static let zenBundleIdentifier = "app.zen-browser.zen"
    static let zenUnknownEditability = "Oops can’t verify that this Zen field is editable. Select text in an editable field and try again."

    nonisolated func selectGeckoWord(_ element: AXUIElement, edit: TextChange) -> AXError {
        guard let range = geckoWordRange(element, edit: edit) else { return .failure }
        return AccessibilityExecution.perform(for: element) {
            AXUIElementSetAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, range)
        }
    }

    /// Gecko maps an index at a paragraph's start onto the preceding leaf, which can include an
    /// empty paragraph that neither its text nor a copy shows. Walk back from inside the word to
    /// keep the start in its own leaf, and require the same offsets and text before using the range.
    nonisolated func geckoWordRange(_ element: AXUIElement, edit: TextChange) -> CFTypeRef? {
        guard let first = edit.original.first, !edit.original.contains(where: \.isNewline),
              let base = markerBase(element),
              let inside = parameterized(element, "AXTextMarkerForIndex", (base + edit.location + first.utf16.count) as CFNumber),
              let start = parameterized(element, "AXPreviousTextMarkerForTextMarker", inside),
              (parameterized(element, "AXIndexForTextMarker", start) as? NSNumber)?.intValue == base + edit.location,
              let end = parameterized(element, "AXTextMarkerForIndex", (base + NSMaxRange(edit.range)) as CFNumber),
              let range = parameterized(element, "AXTextMarkerRangeForUnorderedTextMarkers", [start, end] as CFArray),
              let text = parameterized(element, "AXStringForTextMarkerRange", range) as? String,
              sameText(Self.visible(text), Self.visible(edit.original)), settable(element, "AXSelectedTextMarkerRange") else { return nil }
        return range
    }

    /// A Gecko text field reports its value settable even when read-only, so its app's Edit menu says
    /// instead: Cut is off while text is selected in a field that takes no edits.
    nonisolated func geckoReadOnly(_ element: AXUIElement, role: String) -> Bool {
        guard [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role),
              let selected = attribute(element, kAXSelectedTextAttribute) as? String, !selected.isEmpty,
              let app = NSRunningApplication(processIdentifier: pid(of: element)), Self.isGecko(app), app.bundleIdentifier != Self.zenBundleIdentifier else { return false }
        let readOnly = GeckoEditMenu.readOnly(cutEnabled: cutEnabled(app.processIdentifier), selectedLength: selected.utf16.count)
        if readOnly { Self.captureLog.notice("gecko_read_only cut=off") }
        return readOnly
    }

    /// Whether the app's ⌘X menu item is on: nil when its menu bar has none.
    nonisolated func cutEnabled(_ pid: pid_t) -> Bool? {
        guard let (_, _, cut) = geckoEditCommand(pid, key: "X") else { return nil }
        return (attribute(cut, kAXEnabledAttribute) as? NSNumber)?.boolValue
    }

    /// Find a command by shortcut without relying on the localized Edit menu title.
    nonisolated func geckoEditCommand(_ pid: pid_t, key: String) -> (AXUIElement, AXUIElement, AXUIElement)? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let bar = attribute(app, kAXMenuBarAttribute),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        for title in attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            for menu in attribute(title, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                let items = attribute(menu, kAXChildrenAttribute) as? [AXUIElement] ?? []
                let keys = items.map { item -> (key: String?, modifiers: Int?) in
                    (attribute(item, kAXMenuItemCmdCharAttribute) as? String,
                     (attribute(item, kAXMenuItemCmdModifiersAttribute) as? NSNumber)?.intValue)
                }
                if let command = GeckoEditMenu.commandIndex(keys, key: key) {
                    return (title, menu, items[command])
                }
            }
        }
        return nil
    }

    /// Zen leaves Edit's enabled values stale while closed. Never accept them unless the menu
    /// actually opens, then closes back onto the same field, value and selection.
    nonisolated func zenRefusal(_ element: AXUIElement, strategy: CaptureStrategy, value: String, selection: NSRange) -> CorrectionError? {
        let unknown = CorrectionError.message(Self.zenUnknownEditability), pid = pid(of: element)
        func matchesTarget() -> Bool {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let focused = try? focused(),
                  CFEqual(focused, element) || caretHolder(focused).map({ CFEqual($0, element) }) == true else { return false }
            return self.selection(element, strategy) == selection && text(element, strategy) == value
        }

        // A fresh Paste can establish editability at a caret without changing the clipboard.
        // If Paste is unavailable, an explicit selection lets Cut answer independently of it.
        let key = selection.length > 0 ? "X" : "V"
        guard matchesTarget(), let (title, menu, item) = geckoEditCommand(pid, key: key),
              matchesTarget(), frame(item).map({ !$0.isEmpty }) != true else { return unknown }
        let pressed = AccessibilityExecution.perform(for: title) {
            AXUIElementPerformAction(title, kAXPressAction as CFString)
        }
        guard pressed == .success else { return unknown }
        let opened = zenMenuItemVisible(item, expected: true)
        let enabled = opened ? (attribute(item, kAXEnabledAttribute) as? NSNumber)?.boolValue : nil
        let cancelled = AccessibilityExecution.perform(for: menu) {
            AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        }
        let closed = cancelled == .success && zenMenuItemVisible(item, expected: false)
        switch GeckoEditMenu.zenEditability(opened: opened, closed: closed, sameTarget: matchesTarget(),
                                           enabled: enabled, hasSelection: selection.length > 0) {
        case .editable: return nil
        case .readOnly:
            return .message("This text is read-only, so there’s no draft to correct. Click into a field you can edit.")
        case .unknown: return unknown
        }
    }

    nonisolated func zenMenuItemVisible(_ item: AXUIElement, expected: Bool) -> Bool {
        for attempt in 0..<4 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.015) }
            if (frame(item).map { !$0.isEmpty } == true) == expected { return true }
        }
        return false
    }

    func wakeGecko(_ pid: pid_t) async {
        guard pid != getpid(), AXIsProcessTrusted(), geckoChecked.insert(pid).inserted,
              let app = NSRunningApplication(processIdentifier: pid), Self.isGecko(app) else { return }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.25)
        // Still launching: look again soon, for up to ten seconds, to wake it before a page can focus a field.
        for attempt in 0..<100 where !app.isTerminated {
            if let window = (attribute(element, kAXWindowsAttribute) as? [AXUIElement])?.first {
                _ = attribute(window, kAXChildrenAttribute)
                _ = attribute(element, kAXFocusedUIElementAttribute)
                Self.captureLog.info("gecko_woken bundle=\(app.bundleIdentifier ?? "unknown", privacy: .public) attempt=\(attempt, privacy: .public)")
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Whether the snapshot's editor is in a Gecko app.
    static func isGecko(_ snapshot: EditorSnapshot) -> Bool {
        NSRunningApplication(processIdentifier: snapshot.hostPID ?? snapshot.pid).map(isGecko) ?? false
    }

    /// Every Gecko app ships its engine as Contents/MacOS/XUL.
    static func isGecko(_ app: NSRunningApplication) -> Bool {
        app.bundleURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/MacOS/XUL").path) } ?? false
    }
}
