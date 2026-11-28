/// The action first run's wheel beat asks for. Its reply is written to need Shorten, so Shorten wherever it is now;
/// without it, the action on ↓, else the first one on an arrow of its own. Only one that runs on a model: an agent
/// run leaves the draft where it is.
public extension ActionLibrary {
    var firstRunAction: Action? {
        let candidates = actions.filter { !$0.place.isDiagonal && $0.runsWith.kind == .model }
        return candidates.first(where: Self.isShorten) ?? candidates.first { $0.place == .down } ?? candidates.first
    }

    /// The Shorten starter, by its name or, renamed, by its instruction.
    static func isShorten(_ action: Action) -> Bool {
        guard let shorten = starters.actions.first(where: { $0.name == "Shorten" }) else { return false }
        return action.name == shorten.name || action.instruction == shorten.instruction
    }
}
