import Foundation
import OopsCore

/// Dictate's and Actions' rows, beside the corrections: what `dictations.jsonl` and `actions.jsonl` hold,
/// one line each, counts and names only.
extension Stats {
    struct Dictation: Codable, Identifiable {
        /// `written` into the app, `copied` when no field took it, `empty` when nothing was heard.
        enum Outcome: String, Codable {
            case written, copied, cancelled, empty
            /// What reached the person, so what counts as a use.
            var counts: Bool { self == .written || self == .copied }
        }

        var id: Date { date }
        let date: Date
        let outcome: Outcome
        var words = 0
        /// Microphone time.
        var durationMs = 0
        /// The wait after speaking, until the words landed.
        var seconds: Double?
        /// The speech model, by name.
        var model: String?
        var language: String?
        var app: String?
        /// `DictationCleanupMode`'s raw value.
        var cleanup: String?
        var fillersRemoved = 0
        var vocabularyReplacements = 0
    }

    struct ActionRun: Codable, Identifiable {
        /// `restored`: a later row for an applied run whose draft was put back, as Fix's `reverted` is; the summary
        /// nets it against the applied one.
        enum Outcome: String, Codable {
            case applied, restored, cancelled, failed
            /// A run that wrote, so a use.
            var counts: Bool { self == .applied }
        }

        var id: Date { date }
        let date: Date
        var outcome: Outcome
        var actionID: UUID?
        var name = ""
        /// The value picked for an action that asks, such as Translate's language.
        var choice: String?
        var agent = false
        var model: String?
        var seconds: Double?
        var wordsIn = 0
        var wordsOut = 0
        var app: String?
        /// Where the action sat on the wheel, kept so the wheel still draws once the action is deleted.
        var place: ActionPlace?
        /// For a restore: when the run it puts back was applied, so it counts against that run's range.
        var of: Date?

        /// The row for putting this applied run's draft back: the same action, choice, model and app, nothing timed.
        func restored(at now: Date = .now) -> ActionRun {
            ActionRun(date: now, outcome: .restored, actionID: actionID, name: name, choice: choice, agent: agent, model: model,
                      app: app, place: place, of: date)
        }
    }
}
