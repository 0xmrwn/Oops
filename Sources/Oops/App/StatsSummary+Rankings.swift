import Foundation

/// Models, apps, the hours of the week and the records, across the three features.
extension StatsSummary {
    struct ModelRow: Identifiable {
        let name: String
        /// Median wait for an answer.
        let wait: Double?
        let uses: Int
        /// Fix reverts and action restores over what they could undo; nil for speech models.
        let undone: Double?
        /// The feature that used it most, which colours its bar.
        let feature: StatsFeature
        var id: String { name }
    }

    var models: [ModelRow] {
        var waits: [String: [Double]] = [:], uses: [String: [StatsFeature: Int]] = [:]
        var undoable: [String: Int] = [:], undone: [String: Int] = [:]
        for event in corrections {
            guard let model = event.model else { continue }
            switch event.outcome {
            case .fixed, .clear:
                uses[model, default: [:]][.fix, default: 0] += 1
                if let seconds = event.seconds { waits[model, default: []].append(seconds) }
                if event.outcome == .fixed { undoable[model, default: 0] += 1 }
            case .reverted: undone[model, default: 0] += 1
            case .reapplied: undone[model, default: 0] -= 1
            case .failed: break
            }
        }
        for dictation in spoken {
            guard let model = dictation.model else { continue }
            uses[model, default: [:]][.dictate, default: 0] += 1
            if let seconds = dictation.seconds { waits[model, default: []].append(seconds) }
        }
        for run in actions {
            guard let model = run.model else { continue }
            switch run.outcome {
            case .applied:
                uses[model, default: [:]][.actions, default: 0] += 1
                if let seconds = run.seconds { waits[model, default: []].append(seconds) }
                undoable[model, default: 0] += 1
            case .restored: undone[model, default: 0] += 1
            case .cancelled, .failed: break
            }
        }
        return uses.map { model, byFeature in
            ModelRow(name: model, wait: Self.median(waits[model] ?? []), uses: byFeature.values.reduce(0, +),
                     undone: undoable[model].flatMap { Self.share(min($0, max(0, undone[model] ?? 0)), of: $0) },
                     feature: byFeature.max { ($0.value, $1.key.order) < ($1.value, $0.key.order) }!.key)
        }
        .sorted { ($0.uses, $1.name) > ($1.uses, $0.name) }
        .prefix(6).map(\.self)
    }

    struct AppRow: Identifiable {
        let name: String
        let counts: [StatsFeature: Int]
        var total: Int { counts.values.reduce(0, +) }
        var id: String { name }
    }

    var apps: [AppRow] {
        Dictionary(grouping: uses.filter { $0.app != nil }, by: { $0.app! })
            .map { AppRow(name: $0.key, counts: Dictionary(grouping: $0.value, by: \.feature).mapValues(\.count)) }
            .sorted { ($0.total, $1.name) > ($1.total, $0.name) }
            .prefix(5).map(\.self)
    }

    // MARK: When

    /// Uses by weekday (the calendar's first day first) and hour.
    var hours: [[Int]] {
        var grid = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        for use in uses {
            let parts = calendar.dateComponents([.weekday, .hour], from: use.date)
            guard let weekday = parts.weekday, let hour = parts.hour else { continue }
            grid[(weekday - calendar.firstWeekday + 7) % 7][hour] += 1
        }
        return grid
    }

    /// The short weekday names in the grid's order.
    var weekdays: [String] {
        let names = calendar.shortWeekdaySymbols
        return (0..<7).map { names[($0 + calendar.firstWeekday - 1) % 7] }
    }

    /// "Tue 10–11": the busiest hour of the week.
    var peak: String? {
        let grid = hours
        var best: (day: Int, hour: Int, count: Int)?
        for day in 0..<7 {
            for hour in 0..<24 where grid[day][hour] > (best?.count ?? 0) { best = (day, hour, grid[day][hour]) }
        }
        return best.map { "\(weekdays[$0.day]) \($0.hour)–\($0.hour + 1)" }
    }

    // MARK: Records

    /// Among dictations with their microphone time: seeded ones may have none.
    var longestDictation: Stats.Dictation? { spoken.filter { $0.durationMs > 0 }.max { $0.durationMs < $1.durationMs } }
    var mostFixes: Stats.Event? { corrections.filter { $0.outcome == .fixed }.max { ($0.fixes, $1.date) < ($1.fixes, $0.date) } }

    /// The week with the fewest mistakes per 100 words, among weeks long enough to tell.
    var cleanestWeek: (week: Date, rate: Double)? {
        weeklyRates.filter { $0.words >= Self.cleanestMinimum }.min { $0.rate < $1.rate }.map { ($0.week, $0.rate) }
    }
}
