import Foundation

/// What the scan reports for one task. All factors are 0...1.
struct TaskFactors: Codable, Hashable {
    var unitMinutes: Double
    var physical: Double
    var trust: Double
    var accountability: Double
    var ambiguity: Double
    var beta: Double?
    var automationTier: String?

    init(unitMinutes: Double, physical: Double = 0, trust: Double = 0, accountability: Double = 0,
         ambiguity: Double = 0, beta: Double? = nil, automationTier: String? = nil) {
        self.unitMinutes = unitMinutes
        self.physical = physical
        self.trust = trust
        self.accountability = accountability
        self.ambiguity = ambiguity
        self.beta = beta
        self.automationTier = automationTier
    }
}

enum MoveKind: String, Codable, Hashable {
    case delegate, augment, prepare, climb, hold

    var label: String {
        switch self {
        case .delegate: return "DELEGATE"
        case .augment: return "AUGMENT"
        case .prepare: return "PREPARE"
        case .climb: return "CLIMB"
        case .hold: return "HOLD"
        }
    }
}

struct TaskMove: Codable, Hashable {
    var kind: MoveKind
    var text: String
}

struct WorkTask: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var hoursPerWeek: Double
    /// 0...100. How far the task stands above the water: see docs/ARCHITECTURE.md.
    var elevation: Double
    var factors: TaskFactors?
    var move: TaskMove
    /// The closest O*NET task statement, when the scan matched one.
    var onetTask: String?
}

struct WorkProfile: Codable, Hashable {
    var role: String
    var socCode: String?
    var tasks: [WorkTask]
    var scannedAt: Date?

    var totalHours: Double { tasks.reduce(0) { $0 + $1.hoursPerWeek } }

    /// The same week with some tasks' hours changed (a plan). Unknown ids are ignored.
    func withHours(_ hours: [String: Double]) -> WorkProfile {
        var copy = self
        copy.tasks = tasks.map { task in
            var t = task
            if let h = hours[task.id] { t.hoursPerWeek = h }
            return t
        }
        return copy
    }
}

struct Scenario: Codable, Hashable, Identifiable {
    var id: String
    var label: String
    var doublingMonths: Double
}

/// The current frontier measurement. The newest row in `tide_configs` on the backend.
struct TideConfig: Codable, Hashable {
    var h50Hours: Double
    var measuredAt: String
    var reliability: Double
    var source: String
    var scenarios: [Scenario]

    static let fallback = TideConfig(
        h50Hours: 27,
        measuredAt: "2026-11-20",
        reliability: 0.25,
        source: "METR capability update, 2026-11-20",
        scenarios: [
            Scenario(id: "drift", label: "Drift", doublingMonths: 7.0),
            Scenario(id: "trend", label: "Trend", doublingMonths: 3.6),
            Scenario(id: "foom", label: "FOOM", doublingMonths: 1.65),
        ]
    )

    var trend: Scenario {
        scenarios.first { $0.id == "trend" } ?? Scenario(id: "trend", label: "Trend", doublingMonths: 3.6)
    }
}

enum TaskStatus: String, Hashable {
    case underwater, shoreline, highGround, summit
}
