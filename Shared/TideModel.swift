import Foundation

/// Swift port of pipeline/tideline_model.py. model/test_vectors.json pins all three implementations.
///
/// Everything is measured in doublings of autonomous task length (minutes, log2), mapped to 0...100
/// where 100 is one work-year (2,000 h). Each doubling of the frontier's time horizon raises the water
/// by `pointsPerDoubling`.
enum TideModel {
    static let scaleMaxMinutes = 2000.0 * 60.0
    static let scaleDoublings = log2(scaleMaxMinutes)
    static let pointsPerDoubling = 100.0 / scaleDoublings
    static let shorelineMonths = 6.0

    private static let premiumPhysical = 7.0
    private static let premiumTrust = 3.0
    private static let premiumAccountability = 2.0
    private static let premiumAmbiguity = 1.5

    static func elevation(_ f: TaskFactors) -> Double {
        var d = log2(max(1, f.unitMinutes))
        d += premiumPhysical * unit(f.physical)
        d += premiumTrust * unit(f.trust)
        d += premiumAccountability * unit(f.accountability)
        d += premiumAmbiguity * unit(f.ambiguity)
        if let beta = f.beta {
            switch (beta * 2).rounded() / 2 {
            case 1: d -= 1
            case 0: d += 2
            default: break
            }
        }
        switch f.automationTier {
        case "T0": d += 0.5
        case "T3": d -= 0.5
        case "T4": d -= 1
        default: break
        }
        return round2(clamp(pointsPerDoubling * d))
    }

    static func waterLevel(_ tide: TideConfig) -> Double {
        let minutes = max(1, tide.h50Hours * 60 * tide.reliability)
        return round2(clamp(pointsPerDoubling * log2(minutes)))
    }

    static func level(atMonths months: Double, scenario: Scenario, tide: TideConfig) -> Double {
        clamp(waterLevel(tide) + pointsPerDoubling * months / scenario.doublingMonths)
    }

    /// Negative: already underwater (months since it flooded, on this scenario).
    static func monthsUntilFlood(elevation: Double, scenario: Scenario, tide: TideConfig) -> Double {
        (elevation - waterLevel(tide)) / pointsPerDoubling * scenario.doublingMonths
    }

    static func underwaterShare(_ tasks: [WorkTask], level: Double) -> Double {
        let total = tasks.reduce(0) { $0 + $1.hoursPerWeek }
        guard total > 0 else { return 0 }
        return tasks.filter { $0.elevation < level }.reduce(0) { $0 + $1.hoursPerWeek } / total
    }

    /// Months until more than half the week is underwater. 0 if it already is.
    static func horizonMonths(_ tasks: [WorkTask], scenario: Scenario, tide: TideConfig) -> Double? {
        let total = tasks.reduce(0) { $0 + $1.hoursPerWeek }
        guard total > 0 else { return nil }
        var acc = 0.0
        let sorted = tasks.sorted { ($0.elevation, $0.hoursPerWeek) < ($1.elevation, $1.hoursPerWeek) }
        for task in sorted {
            acc += task.hoursPerWeek
            if acc / total > 0.5 {
                return max(0, monthsUntilFlood(elevation: task.elevation, scenario: scenario, tide: tide))
            }
        }
        return nil
    }

    static func status(of task: WorkTask, in tasks: [WorkTask], tide: TideConfig) -> TaskStatus {
        let months = monthsUntilFlood(elevation: task.elevation, scenario: tide.trend, tide: tide)
        if months <= 0 { return .underwater }
        if months <= shorelineMonths { return .shoreline }
        let top = tasks.map(\.elevation).max() ?? task.elevation
        return task.elevation >= top ? .summit : .highGround
    }

    /// Calendar month label for a point `months` after the tide measurement.
    static func monthLabel(_ months: Double, from start: Date = .now) -> String {
        let date = Calendar.current.date(byAdding: .month, value: Int(months.rounded()), to: start) ?? start
        return date.formatted(.dateTime.month(.abbreviated).year())
    }

    private static func unit(_ x: Double) -> Double { x.isFinite ? min(1, max(0, x)) : 0 }
    private static func clamp(_ x: Double) -> Double { min(100, max(0, x)) }
    private static func round2(_ x: Double) -> Double { (x * 100).rounded() / 100 }
}
