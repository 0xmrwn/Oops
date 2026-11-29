import Foundation
import OopsCore

/// Each run's row in the stats: model runs and agent runs alike, counts and names only. A draft put back later is a row
/// of its own (`Stats.ActionRun.restored`), as Fix's revert is. Runs from Settings' Try never count.
extension ActionSession {
    /// The row a run of `invocation` starts with, before anything is read; `model` by name.
    func row(_ invocation: ActionInvocation, model: String?, agent: Bool) -> Stats.ActionRun {
        var row = Stats.ActionRun(date: .now, outcome: .failed, name: Self.name(invocation), agent: agent, model: model)
        if case let .saved(action, value) = invocation { row.actionID = action.id; row.place = action.place; row.choice = value }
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
