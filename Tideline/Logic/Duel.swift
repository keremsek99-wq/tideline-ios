import Foundation

/// One task in a duel: the week it comes from (a job in the Atlas, or the user's own) and the task.
struct DuelCard: Identifiable, Hashable {
    let id: String
    let source: String
    let task: WorkTask
    let mine: Bool
}

struct DuelRound: Identifiable, Hashable {
    let left: DuelCard
    let right: DuelCard
    var id: String { left.id + "|" + right.id }
    var drier: DuelCard { left.task.elevation >= right.task.elevation ? left : right }
    var wetter: DuelCard { drier.id == left.id ? right : left }
}

/// "Which task stays dry longer?" Two tasks from different weeks, far enough apart that the model's answer is
/// clear, and the one factor that separates them. The game teaches the scales the scores come from.
enum Duel {
    /// Points apart, so a round never hinges on noise in the scores. 4 points is about 2.4 months on Trend.
    static let minimumGap = 4.0

    static func round<G: RandomNumberGenerator>(from pool: [DuelCard], avoiding recent: Set<String> = [],
                                                using rng: inout G) -> DuelRound? {
        let fresh = pool.filter { !recent.contains($0.id) }
        let candidates = fresh.count >= 6 ? fresh : pool
        guard candidates.count >= 2 else { return nil }
        for _ in 0..<80 {
            let a = candidates.randomElement(using: &rng)!
            let b = candidates.randomElement(using: &rng)!
            guard a.source != b.source, abs(a.task.elevation - b.task.elevation) >= minimumGap else { continue }
            return DuelRound(left: a, right: b)
        }
        return nil
    }

    /// The part of the elevation that separates the two tasks most, as one sentence.
    static func reason(drier: WorkTask, wetter: WorkTask) -> String {
        guard let hf = drier.factors, let lf = wetter.factors else {
            return "The drier task stands higher on the scales: longer, more trusted or more accountable work."
        }
        let high = Dictionary(TaskInsights.breakdown(hf).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let low = Dictionary(TaskInsights.breakdown(lf).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func gap(_ id: String) -> Double { (high[id]?.points ?? 0) - (low[id]?.points ?? 0) }
        let ids = Set(high.keys).union(low.keys).sorted()
        guard let top = ids.max(by: { gap($0) < gap($1) }), gap(top) > 0 else {
            return "They differ on several small things that add up."
        }
        if top == "unit" {
            return "One unit of \(drier.name) is about \(TaskInsights.duration(hf.unitMinutes)) of work; " +
                "\(wetter.name) is about \(TaskInsights.duration(lf.unitMinutes)). Longer pieces stay out of reach longer."
        }
        if let part = high[top], part.points > 0 {
            return "\(drier.name): \(lowerFirst(part.detail))."
        }
        if let part = low[top] {
            return "\(wetter.name): \(lowerFirst(part.detail))."
        }
        return "They differ on several small things that add up."
    }

    /// "Done partly on site" → "done partly on site"; leaves "O*NET rates…" alone.
    private static func lowerFirst(_ s: String) -> String {
        guard s.count > 1, s.dropFirst().first?.isLowercase == true else { return s }
        return s.prefix(1).lowercased() + s.dropFirst()
    }

    /// Cards from Atlas weeks, plus the user's own tasks when there are any.
    static func pool(jobs: [(title: String, tasks: [WorkTask])], mine: WorkProfile?) -> [DuelCard] {
        var cards: [DuelCard] = []
        for job in jobs {
            for task in job.tasks where task.hoursPerWeek > 0 {
                cards.append(DuelCard(id: "\(job.title)|\(task.id)", source: job.title, task: task, mine: false))
            }
        }
        if let mine {
            for task in mine.tasks where task.hoursPerWeek > 0 {
                cards.append(DuelCard(id: "mine|\(task.id)", source: "Your week", task: task, mine: true))
            }
        }
        return cards
    }
}

/// SplitMix64. The same day gives the same rounds on every phone.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The daily duel: five rounds from the popular Atlas jobs, the same for everyone that day, played once.
extension Duel {
    static let dailyRounds = 5

    /// Day 1 is 1 Dec 2026, in the user's own calendar.
    static func dayNumber(_ date: Date = .now, calendar: Calendar = .current) -> Int {
        let first = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        return days + 1
    }

    static func daily(from pool: [DuelCard], day: Int) -> [DuelRound] {
        var rng = SeededGenerator(seed: UInt64(max(day, 1)) &* 0x2545_F491_4F6C_DD1D)
        let ordered = pool.sorted { $0.id < $1.id }
        var used = Set<String>()
        var rounds: [DuelRound] = []
        for _ in 0..<(dailyRounds * 4) where rounds.count < dailyRounds {
            guard let r = round(from: ordered, avoiding: used, using: &rng) else { break }
            guard !used.contains(r.left.id), !used.contains(r.right.id) else { continue }
            used.formUnion([r.left.id, r.right.id])
            rounds.append(r)
        }
        return rounds
    }

    static func shareText(day: Int, results: [Bool]) -> String {
        let grid = results.map { $0 ? "🟦" : "🟥" }.joined()
        return "Above Water · Tide duel #\(day)\n\(grid) \(results.filter { $0 }.count)/\(results.count)\n" +
            "Which task stays dry longer? Above Water on the App Store"
    }
}

/// Today's answers and the run of days played, in UserDefaults.
struct DailyDuelRecord {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func results(day: Int) -> [Bool] {
        defaults.integer(forKey: "dailyDay") == day ? (defaults.array(forKey: "dailyResults") as? [Bool] ?? []) : []
    }

    func record(_ correct: Bool, day: Int) {
        var results = results(day: day)
        guard results.count < Duel.dailyRounds else { return }
        results.append(correct)
        defaults.set(day, forKey: "dailyDay")
        defaults.set(results, forKey: "dailyResults")
        if results.count == Duel.dailyRounds {
            let last = defaults.integer(forKey: "dailyLastCompleted")
            let run = last == day - 1 ? defaults.integer(forKey: "dailyRun") + 1 : 1
            defaults.set(run, forKey: "dailyRun")
            defaults.set(day, forKey: "dailyLastCompleted")
            defaults.set(max(run, defaults.integer(forKey: "dailyBestRun")), forKey: "dailyBestRun")
        }
    }

    /// Days in a row with a finished daily duel, counting today or yesterday.
    func run(today: Int) -> Int {
        let last = defaults.integer(forKey: "dailyLastCompleted")
        return last >= today - 1 ? defaults.integer(forKey: "dailyRun") : 0
    }

    func done(day: Int) -> Bool { results(day: day).count >= Duel.dailyRounds }

    /// The longest run of finished days so far.
    var bestRun: Int { defaults.integer(forKey: "dailyBestRun") }
}
