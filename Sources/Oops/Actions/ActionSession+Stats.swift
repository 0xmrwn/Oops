import Foundation
import OopsCore

/// Each run's row in the stats: model runs and agent runs alike, counts and names only. A draft put back later is a row
/// of its own (`Stats.ActionRun.restored`), as Fix's revert is. Runs from Settings' Try never count.
extension ActionSession {
    /// The row a run of `invocation` starts with, before anything is read; `model` by name. Nothing typed is kept: a
    /// typed instruction has no name here, and a value typed at a choice ring, rather than one of the action's own,
    /// is no choice.
    func row(_ invocation: ActionInvocation, model: String?, agent: Bool) -> Stats.ActionRun {
        var row = Stats.ActionRun(date: .now, outcome: .failed, agent: agent, model: model)
        if case let .saved(action, value) = invocation {
            row.actionID = action.id; row.name = action.name; row.place = action.place
            row.choice = value.flatMap { value in action.choice?.ordered.contains(value) == true ? value : nil }
        }
        return row
    }

    func modelName(_ run: ActionModelRun) -> String? { providers.actionModel(run).map { providers.modelName($0.choice) } }

    /// Counts a finished run as it ended.
    func count(_ row: Stats.ActionRun, _ outcome: ActionOutcome, inTry: Bool) {
        guard !inTry, let ended = Self.counted(outcome) else { return }
        var row = row
        row.outcome = ended
        counted(row)
    }

    /// A held answer was never written, so the run failed to do its job, though it can be copied.
    static func counted(_ outcome: ActionOutcome) -> Stats.ActionRun.Outcome? {
        switch outcome {
        case .written: .applied
        case .cancelled: .cancelled
        case .failed, .held: .failed
        case .restored: nil
        }
    }
}
