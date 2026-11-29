import Foundation

public enum ActionLibraryError: Error, Equatable, Sendable { case full, placeTaken, duplicate }

/// Everything Actions keeps: the saved actions and how an instruction typed on the fly runs.
public struct ActionLibrary: Codable, Equatable, Sendable {
    public static let limit = 8
    public var version: Int, actions: [Action], typed: ActionRunsWith

    public init(version: Int = 1, actions: [Action] = [], typed: ActionRunsWith = .sameAsFix) {
        self.version = version
        self.actions = actions
        self.typed = typed
    }

    /// What a new library holds. They are ordinary actions, edited and deleted like any other.
    public static let starters = ActionLibrary(actions: [
        Action(symbol: "wand.and.stars", name: "Polish",
               instruction: "Rewrite the text so it reads clearly and flows well: fix awkward phrasing, tighten loose sentences and correct mistakes. "
                   + "Keep my meaning, my voice and how formal or casual it is, and keep it about the same length. Don't add anything new.",
               place: .up),
        Action(symbol: "globe", name: "Translate",
               instruction: "Translate the text into " + Action.choiceMark + " so it reads as if it had been written in that language. "
                   + "Keep the tone and how formal or casual it is, keep the formatting, and leave names, links and code as they are. "
                   + "If the text is already in that language, return it unchanged.",
               choice: ActionChoice(name: "Language", values: [.up: "English", .right: "French", .down: "Spanish", .left: "German"]), place: .right),
        Action(symbol: "arrow.down.right.and.arrow.up.left", name: "Shorten",
               instruction: "Cut the text down to as few words as you can. Keep what the reader needs to know or do, with its names, numbers and dates, "
                   + "and keep my voice. Cut greetings, thanks, hedging, background and anything the reader can do without.",
               place: .down),
        Action(symbol: "text.bubble", name: "Tone",
               instruction: "Rewrite the text so its tone is " + Action.choiceMark + ". Change only how it is said: keep every fact, name and request, "
                   + "add nothing new, and keep it about the same length. If the tone is already right, change very little.",
               choice: ActionChoice(name: "Tone", values: [.up: "Formal", .right: "Friendly", .down: "Direct", .left: "Softer"]), place: .left),
    ])

    public func action(at place: ActionPlace) -> Action? { actions.first { $0.place == place } }

    public mutating func add(_ action: Action) throws {
        guard actions.count < Self.limit else { throw ActionLibraryError.full }
        guard !actions.contains(where: { $0.id == action.id }) else { throw ActionLibraryError.duplicate }
        guard self.action(at: action.place) == nil else { throw ActionLibraryError.placeTaken }
        actions.append(action.normalized())
    }

    public mutating func update(_ action: Action) {
        guard let index = actions.firstIndex(where: { $0.id == action.id }) else { return }
        move(action.id, to: action.place)
        actions[index] = action.normalized()
    }

    /// An action already at `place` takes the place the moved one leaves; nothing else moves.
    public mutating func move(_ id: UUID, to place: ActionPlace) {
        guard let index = actions.firstIndex(where: { $0.id == id }), actions[index].place != place else { return }
        if let other = actions.firstIndex(where: { $0.place == place }) { actions[other].place = actions[index].place }
        actions[index].place = place
    }

    public mutating func remove(_ id: UUID) { actions.removeAll { $0.id == id } }
}
