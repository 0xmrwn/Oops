import AppKit
import OopsCore

/// Only the last whole field checked by Fix can qualify. Keep the text and the identifiers needed
/// to prove an append, without retaining its old snapshot or any provider credentials.
struct CheckedDraft {
    let text: String
    let protectedThrough: Int
    let element: AXUIElement
    let window: AXUIElement
    let pid: pid_t
    let page: String?
    let strategy: CaptureStrategy
    let revision: Int
    let promptVersion: String
    let expires: ContinuousClock.Instant

    init?(_ snapshot: EditorSnapshot, text: String, revision: Int, promptVersion: String, now: ContinuousClock.Instant = .now) {
        guard snapshot.transaction.selection.length == 0, snapshot.strategy != .copy, let window = snapshot.window,
              !snapshot.webContent || snapshot.page != nil && !DisplayOrder.rightToLeft(text) else { return nil }
        self.text = text; protectedThrough = snapshot.transaction.range.location
        element = snapshot.element; self.window = window; pid = snapshot.pid; page = snapshot.page; strategy = snapshot.strategy
        self.revision = revision; self.promptVersion = promptVersion; expires = now + .seconds(CorrectionToggle.window)
    }

    func matches(_ snapshot: EditorSnapshot, revision: Int, promptVersion: String, now: ContinuousClock.Instant = .now) -> Bool {
        guard snapshot.transaction.selection.length == 0, now < expires, revision == self.revision, promptVersion == self.promptVersion,
              snapshot.pid == pid, snapshot.strategy == strategy, snapshot.page == page, CFEqual(snapshot.element, element),
              let window = snapshot.window, CFEqual(window, self.window) else { return false }
        return !snapshot.webContent || !DisplayOrder.rightToLeft(snapshot.transaction.before)
    }
}

extension CorrectionSession {
    func rememberChecked(_ attempt: Attempt, snapshot: EditorSnapshot, text: String) {
        forgetChecked()
        guard attempt.trace.dropped == nil,
              let record = CheckedDraft(snapshot, text: text, revision: attempt.provider.revision, promptVersion: attempt.provider.promptVersion)
        else { return }
        checkedDraft = record
        // Capture the deadline alone. Cancelling an older timer releases its draft immediately.
        checkedExpiry = Task { [weak self, expires = record.expires] in
            try? await Task.sleep(until: expires, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.checkedDraft = nil
        }
    }

    func forgetChecked() {
        checkedExpiry?.cancel(); checkedExpiry = nil; checkedDraft = nil
    }
}
