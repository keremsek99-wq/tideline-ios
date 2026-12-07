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
