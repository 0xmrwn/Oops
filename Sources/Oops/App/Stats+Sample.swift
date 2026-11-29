import Foundation
import OopsCore

/// Generated use for previews and snapshots, the same on every launch: six weeks of fixes, dictation
/// taken up three weeks ago and Actions two weeks ago, so the activity chart shows each arriving.
extension Stats {
    private static let apps = ["Slack", "Mail", "Microsoft Teams", "Claude", "Notes", "Linear"]

    static func sample(now: Date = .now) -> [Event] {
        var generator = SeededGenerator(seed: 7)
        let models = ["GPT-6 Luna", "Haiku 5.5", "Sonnet 5.5", "qwen3-8b"]
        var events: [Event] = []
        for day in 0..<45 {
            let weekend = Calendar.current.isDateInWeekend(now.addingTimeInterval(Double(-day) * 86_400))
            for _ in 0..<Int.random(in: weekend ? 2...12 : 18...60, using: &generator) {
                let date = now.addingTimeInterval(Double(-day) * 86_400 - Double.random(in: 0...50_000, using: &generator))
                let words = Int.random(in: 4...140, using: &generator)
                let roll = Double.random(in: 0...1, using: &generator)
                let outcome: Event.Outcome = roll < 0.04 ? .failed : roll < 0.07 ? .reverted : roll < 0.27 ? .clear : .fixed
                let model = models[Int.random(in: 0..<models.count, using: &generator)]
                let seconds = (model == "qwen3-8b" ? 0.6 : model == "Haiku 5.5" ? 1.1 : 1.8) + Double.random(in: 0...0.9, using: &generator)
                events.append(Event(date: date, outcome: outcome, words: words,
                                    fixes: outcome == .fixed ? Int.random(in: 1...max(1, words / 14), using: &generator) : 0,
                                    seconds: outcome == .reverted ? nil : seconds, model: model,
                                    app: apps[Int.random(in: 0..<apps.count, using: &generator)]))
            }
        }
        return events.sorted { $0.date < $1.date }
    }

    static func sampleDictations(now: Date = .now) -> [Dictation] {
        var generator = SeededGenerator(seed: 11)
        var dictations: [Dictation] = []
        for day in 0..<21 {
            let weekend = Calendar.current.isDateInWeekend(now.addingTimeInterval(Double(-day) * 86_400))
            // More each week as the habit forms.
            let most = (weekend ? 3 : 10) - day / 5
            for _ in 0..<Int.random(in: 0...max(1, most), using: &generator) {
                let date = now.addingTimeInterval(Double(-day) * 86_400 - Double.random(in: 0...50_000, using: &generator))
                let french = Double.random(in: 0...1, using: &generator) < 0.3
                let model = french ? (Bool.random(using: &generator) ? "Whisper large-v3-turbo" : "Parakeet v3")
                    : (Double.random(in: 0...1, using: &generator) < 0.8 ? "Parakeet Unified English" : "Whisper large-v3-turbo")
                let roll = Double.random(in: 0...1, using: &generator)
                let outcome: Dictation.Outcome = roll < 0.03 ? .empty : roll < 0.08 ? .cancelled : roll < 0.15 ? .copied : .written
                let words = outcome.counts ? Int.random(in: 8...160, using: &generator) : 0
                let pace = Double.random(in: 120...165, using: &generator)
                dictations.append(Dictation(
                    date: date, outcome: outcome, words: words,
                    durationMs: Int(Double(max(words, 6)) / pace * 60_000),
                    seconds: outcome.counts ? (model.hasPrefix("Whisper") ? 0.9 : 0.35) + Double.random(in: 0...0.5, using: &generator) : nil,
                    model: model, language: french ? "fr" : "en", app: apps[Int.random(in: 0..<apps.count, using: &generator)],
                    cleanup: DictationCleanupMode.basic.rawValue,
                    fillersRemoved: outcome.counts ? Int.random(in: 0...3, using: &generator) : 0,
                    vocabularyReplacements: Int.random(in: 0...10, using: &generator) == 0 ? 1 : 0))
            }
        }
        return dictations.sorted { $0.date < $1.date }
    }

    static func sampleActions(now: Date = .now) -> [ActionRun] {
        var generator = SeededGenerator(seed: 13)
        // The starters at their places, with fixed ids so the sample stays the same; how often each runs,
        // and how much it changes the length.
        let starters = ActionLibrary.starters.actions
        let weights: [String: Double] = ["Polish": 0.4, "Translate": 0.25, "Shorten": 0.2, "Tone": 0.15]
        let lengths: [String: ClosedRange<Double>] = ["Polish": 0.92...1.04, "Translate": 1.02...1.18, "Shorten": 0.4...0.65, "Tone": 0.98...1.1]
        let picks: [String: [String]] = ["Translate": ["French", "French", "French", "English", "Spanish", "German"],
                                         "Tone": ["Friendly", "Formal", "Direct", "Softer"]]
        let models = ["Haiku 5.5", "Haiku 5.5", "Sonnet 5.5", "GPT-6 Luna"]
        var runs: [ActionRun] = []
        for day in 0..<14 {
            let weekend = Calendar.current.isDateInWeekend(now.addingTimeInterval(Double(-day) * 86_400))
            for _ in 0..<Int.random(in: weekend ? 0...1 : 1...(7 - day / 3), using: &generator) {
                let date = now.addingTimeInterval(Double(-day) * 86_400 - Double.random(in: 0...50_000, using: &generator))
                var roll = Double.random(in: 0...1, using: &generator)
                let action = starters.first { roll -= weights[$0.name] ?? 0; return roll < 0 } ?? starters[0]
                let outcomeRoll = Double.random(in: 0...1, using: &generator)
                let rolled: ActionRun.Outcome = outcomeRoll < 0.04 ? .failed : outcomeRoll < 0.1 ? .cancelled
                    : outcomeRoll < (action.name == "Tone" ? 0.3 : 0.17) ? .restored : .applied
                // A restored run is applied first, then put back: a row for each, as recording keeps them.
                let wrote = rolled == .applied || rolled == .restored
                let wordsIn = Int.random(in: 20...220, using: &generator)
                let model = models[Int.random(in: 0..<models.count, using: &generator)]
                let run = ActionRun(
                    date: date, outcome: wrote ? .applied : rolled,
                    actionID: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(starters.firstIndex { $0.id == action.id } ?? 0)"),
                    name: action.name, choice: picks[action.name]?.randomElement(using: &generator), agent: false, model: model,
                    seconds: rolled == .cancelled ? nil : (model == "Sonnet 5.5" ? 3.2 : 1.6) + Double.random(in: 0...1.4, using: &generator),
                    wordsIn: wordsIn,
                    wordsOut: wrote ? Int(Double(wordsIn) * Double.random(in: lengths[action.name] ?? 1...1, using: &generator)) : 0,
                    app: apps[Int.random(in: 0..<apps.count, using: &generator)], place: action.place)
                runs.append(run)
                if rolled == .restored { runs.append(run.restored(at: date.addingTimeInterval(90))) }
            }
        }
        return runs.sorted { $0.date < $1.date }
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
