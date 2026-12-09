import Foundation

/// What the user has explored, kept on the phone: islands opened in the Atlas and duel rounds played.
/// Feeds the Logbook's milestones; nothing here leaves the device.
struct Logbook {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    struct Island: Identifiable, Hashable {
        let soc: String
        let title: String
        let underwater: Double
        var id: String { soc }
    }

    /// Opened islands, highest water first.
    var islands: [Island] {
        let shares = defaults.dictionary(forKey: "logIslands") as? [String: Double] ?? [:]
        let titles = defaults.dictionary(forKey: "logIslandTitles") as? [String: String] ?? [:]
        return shares.map { Island(soc: $0.key, title: titles[$0.key] ?? $0.key, underwater: $0.value) }
            .sorted { ($0.underwater, $1.title) > ($1.underwater, $0.title) }
    }

    func visit(soc: String, title: String, underwater: Double) {
        var shares = defaults.dictionary(forKey: "logIslands") as? [String: Double] ?? [:]
        var titles = defaults.dictionary(forKey: "logIslandTitles") as? [String: String] ?? [:]
        shares[soc] = underwater
        titles[soc] = title
        defaults.set(shares, forKey: "logIslands")
        defaults.set(titles, forKey: "logIslandTitles")
    }

    var duelPlayed: Int { defaults.integer(forKey: "logDuelPlayed") }
    var duelRight: Int { defaults.integer(forKey: "logDuelRight") }

    func duel(right: Bool) {
        defaults.set(duelPlayed + 1, forKey: "logDuelPlayed")
        if right { defaults.set(duelRight + 1, forKey: "logDuelRight") }
    }

    func milestones(hasIsland: Bool, checkIns: Int, bestStreak: Int, bestDayRun: Int) -> [Milestone] {
        let opened = islands
        return [
            Milestone(id: "landfall", title: "First landfall", detail: "Measure your own week.",
                      current: hasIsland ? 1 : 0, target: 1),
            Milestone(id: "cartographer", title: "Cartographer", detail: "Open 10 islands in the Atlas.",
                      current: opened.count, target: 10),
            Milestone(id: "high-ground", title: "High ground", detail: "Find a job with less than 10% of its week underwater.",
                      current: opened.contains { $0.underwater < 0.10 } ? 1 : 0, target: 1),
            Milestone(id: "deep-water", title: "Deep water", detail: "Find a job with more than 75% of its week underwater.",
                      current: opened.contains { $0.underwater > 0.75 } ? 1 : 0, target: 1),
            Milestone(id: "tide-reader", title: "Tide reader", detail: "Call 25 duel rounds right.",
                      current: duelRight, target: 25),
            Milestone(id: "unbroken", title: "Unbroken", detail: "Call 10 endless duel rounds in a row.",
                      current: bestStreak, target: 10),
            Milestone(id: "seven-tides", title: "Seven tides", detail: "Finish the daily duel 7 days running.",
                      current: bestDayRun, target: 7),
            Milestone(id: "logkeeper", title: "Logkeeper", detail: "Log 4 weeks in the weekly check-in.",
                      current: checkIns, target: 4),
            Milestone(id: "explorer", title: "Explorer", detail: "Open 40 islands in the Atlas.",
                      current: opened.count, target: 40),
        ]
    }
}

struct Milestone: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let current: Int
    let target: Int
    var done: Bool { current >= target }
    var progress: Double { min(1, Double(current) / Double(max(target, 1))) }
}
