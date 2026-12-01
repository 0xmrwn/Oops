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
    struct Configuration: Equatable {
        let revision: Int
        let promptVersion: String
    }

    let configuration: Configuration
    let expires: ContinuousClock.Instant

    init?(_ snapshot: EditorSnapshot, captured: String, text: String, revision: Int, promptVersion: String, now: ContinuousClock.Instant = .now) {
        // A whole-field apply may have rebased the model's edits onto text it never saw.
        guard sameText(snapshot.transaction.before, captured), snapshot.transaction.selection.length == 0, snapshot.strategy != .copy, let window = snapshot.window,
              !snapshot.webContent || snapshot.page != nil && !DisplayOrder.rightToLeft(text) else { return nil }
        self.text = text; protectedThrough = snapshot.transaction.range.location
        element = snapshot.element; self.window = window; pid = snapshot.pid; page = snapshot.page; strategy = snapshot.strategy
        configuration = Configuration(revision: revision, promptVersion: promptVersion); expires = now + .seconds(CorrectionToggle.window)
    }

    func matches(_ snapshot: EditorSnapshot, revision: Int, promptVersion: String, now: ContinuousClock.Instant = .now) -> Bool {
        guard snapshot.transaction.selection.length == 0, now < expires, revision == configuration.revision, promptVersion == configuration.promptVersion,
              snapshot.pid == pid, snapshot.strategy == strategy, snapshot.page == page, CFEqual(snapshot.element, element),
              let window = snapshot.window, CFEqual(window, self.window) else { return false }
        return !snapshot.webContent || !DisplayOrder.rightToLeft(snapshot.transaction.before)
    }
}

extension CorrectionSession {
    func rememberChecked(_ attempt: Attempt, snapshot: EditorSnapshot, text: String) {
        guard let captured = attempt.snapshot, attempt.trace.dropped == nil else { setChecked(nil); return }
        setChecked(CheckedDraft(snapshot, captured: captured.transaction.before, text: text, revision: attempt.provider.revision, promptVersion: attempt.provider.promptVersion))
    }

    func setChecked(_ record: CheckedDraft?) {
        checkedExpiry?.cancel()
        checkedDraft = record
        guard let record else { checkedExpiry = nil; return }
        // Capture the deadline alone. Cancelling an older timer releases its draft immediately.
        checkedExpiry = Task { [weak self, expires = record.expires] in
            try? await Task.sleep(until: expires, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.checkedDraft = nil
        }
    }
}
