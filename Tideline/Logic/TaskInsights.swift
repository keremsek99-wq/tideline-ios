import Foundation

/// One part of a task's elevation, in points on the 0...100 scale.
struct ElevationPart: Identifiable, Hashable {
    let id: String
    let label: String
    let detail: String
    let points: Double
}

/// A change in how a task is done that would raise it out of the water.
struct Lift: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    /// Points gained on the 0...100 scale.
    let gain: Double
    let newElevation: Double
}

/// Explanations built from the same model the scores come from (TideModel), so the numbers add up.
enum TaskInsights {
    private static let premiums: [(id: String, weight: Double)] = [
        ("physical", 7), ("trust", 3), ("accountability", 2), ("ambiguity", 1.5),
    ]

    /// How a task's elevation is put together. The parts sum to the elevation before it is clamped to 0...100.
    static func breakdown(_ f: TaskFactors) -> [ElevationPart] {
        let p = TideModel.pointsPerDoubling
        var parts: [ElevationPart] = [
            ElevationPart(
                id: "unit", label: "Length of one unit",
                detail: "About \(duration(f.unitMinutes)) of focused work, end to end",
                points: p * log2(max(1, f.unitMinutes))
            ),
        ]
        let values: [String: Double] = [
            "physical": f.physical, "trust": f.trust, "accountability": f.accountability, "ambiguity": f.ambiguity,
        ]
        for premium in premiums {
            let v = min(1, max(0, values[premium.id] ?? 0))
            guard v > 0 else { continue }
            parts.append(ElevationPart(
                id: premium.id, label: label(premium.id), detail: levelText(premium.id, v),
                points: p * premium.weight * v
            ))
        }
        if let beta = f.beta {
            let rounded = (beta * 2).rounded() / 2
            if rounded == 1 {
                parts.append(ElevationPart(id: "beta", label: "Exposure rating",
                                           detail: "O*NET rates this task directly exposed to language models", points: -p))
            } else if rounded == 0 {
                parts.append(ElevationPart(id: "beta", label: "Exposure rating",
                                           detail: "O*NET rates this task unexposed to language models", points: 2 * p))
            }
        }
        switch f.automationTier {
        case "T0": parts.append(ElevationPart(id: "tier", label: "Automation tier", detail: "Rated hard to automate", points: 0.5 * p))
        case "T3": parts.append(ElevationPart(id: "tier", label: "Automation tier", detail: "Rated partly automatable", points: -0.5 * p))
        case "T4": parts.append(ElevationPart(id: "tier", label: "Automation tier", detail: "Rated highly automatable", points: -p))
        default: break
        }
        return parts
    }

    /// Up to three changes that would raise the task most, strongest first.
    static func lifts(for f: TaskFactors) -> [Lift] {
        let base = TideModel.elevation(f)
        var out: [Lift] = []

        var bigger = f
        bigger.unitMinutes = min(120_000, f.unitMinutes * 2)
        out.append(lift("unit", "Own bigger pieces",
                        "Take the whole deliverable end to end, not the parts a model can split off.", base, bigger))

        var trust = f
        trust.trust = min(1, f.trust + 0.5)
        out.append(lift("trust", "Make it relationship-led",
                        "Do the parts where people need to trust you: in the room, on the call, over time.", base, trust))

        var sign = f
        sign.accountability = min(1, f.accountability + 0.5)
        out.append(lift("accountability", "Own the sign-off",
                        "Put your name on the outcome: approvals, decisions, the responsibility when it goes wrong.", base, sign))

        var open = f
        open.ambiguity = min(1, f.ambiguity + 0.5)
        out.append(lift("ambiguity", "Take the undefined part",
                        "Work on the questions without a procedure: direction, trade-offs, judgment calls.", base, open))

        if f.physical > 0 {
            var there = f
            there.physical = min(1, f.physical + 0.25)
            out.append(lift("physical", "Be there in person",
                            "Do more of it hands-on and on site, where a model can't follow.", base, there))
        }
        return Array(out.filter { $0.gain >= 1 }.sorted { $0.gain > $1.gain }.prefix(3))
    }

    private static func lift(_ id: String, _ title: String, _ detail: String, _ base: Double, _ changed: TaskFactors) -> Lift {
        let new = TideModel.elevation(changed)
        return Lift(id: id, title: title, detail: detail, gain: new - base, newElevation: new)
    }

    private static func label(_ id: String) -> String {
        switch id {
        case "physical": return "Physical work"
        case "trust": return "Trust"
        case "accountability": return "Accountability"
        default: return "Ambiguity"
        }
    }

    private static func levelText(_ id: String, _ v: Double) -> String {
        let strength: String
        switch v {
        case ..<0.375: strength = "a little"
        case ..<0.625: strength = "partly"
        case ..<0.875: strength = "largely"
        default: strength = "entirely"
        }
        switch id {
        case "physical": return "Done \(strength) with hands, body or on site"
        case "trust": return "Its value rests \(strength) on people trusting you"
        case "accountability": return "Someone \(v >= 0.75 ? "formally signs off and carries the risk" : "owns the outcome")"
        default: return "Goals are \(strength) open; needs judgment, not a procedure"
        }
    }

    static func duration(_ minutes: Double) -> String {
        switch minutes {
        case ..<60: return "\(Int(minutes.rounded())) min"
        case ..<(60 * 8): return Format.hours(((minutes / 60) * 2).rounded() / 2)
        case ..<(60 * 40):
            let days = Int((minutes / (60 * 8)).rounded())
            return days == 1 ? "1 day" : "\(days) days"
        default:
            let weeks = Int((minutes / (60 * 40)).rounded())
            return weeks == 1 ? "1 week" : "\(weeks) weeks"
        }
    }
}
