import Foundation

enum SessionKind: String, Codable, Hashable, Sendable {
    case strengthA, strengthB, cardio, easy, benchmark
    case hiit
    case zoneTwo

    func suggestedTitle(lowImpact: Bool) -> String {
        if self == .cardio && lowImpact { return String(localized: "Low-impact cardio") }
        return String(localized: String.LocalizationValue(title))
    }

    var title: String {
        switch self {
        case .strengthA: return "Strength A"
        case .strengthB: return "Strength B"
        case .cardio: return "Run / walk"
        case .easy: return "Easy walk + mobility"
        case .benchmark: return "Re-test"
        case .hiit: return "HIIT class"
        case .zoneTwo: return "Zone 2 cardio"
        }
    }
}

struct ProgramSession: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var kind: SessionKind
    var plan: WorkoutPlan
    var customAssignmentID: UUID?
    var equipmentLocationID: String?

    func displayTitle(lowImpact: Bool) -> String {
        customAssignmentID == nil ? kind.suggestedTitle(lowImpact: lowImpact) : plan.title
    }
}

struct ProgramWeek: Codable, Hashable, Sendable {
    var number: Int
    var isDeload: Bool
    var sessions: [ProgramSession]
}

/// Four-week blocks in order. After Peak, Peak repeats from the newest benchmark.
enum ProgramLevel: String, Codable, CaseIterable, Hashable, Sendable {
    case foundations, build, peak

    var title: String {
        switch self {
        case .foundations: return "Foundations"
        case .build: return "Build"
        case .peak: return "Peak"
        }
    }

    var next: ProgramLevel {
        switch self {
        case .foundations: return .build
        case .build, .peak: return .peak
        }
    }
}

struct Program: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var title: String
    var weeks: [ProgramWeek]
    /// Nil in data saved before Phase 2 (those programs were Foundations).
    var level: ProgramLevel?
    var goal: TrainingGoal?
    var customRotation: CustomPlanRotation?
    var savedPlanCalendar: Bool?

    var resolvedLevel: ProgramLevel { level ?? .foundations }
    var resolvedGoal: TrainingGoal { goal ?? .generalFitness }
}

enum TrainingGoal: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case generalFitness, strength, muscleGrowth, endurance, mobility, returnToExercise, fiveK

    var id: String { rawValue }

    var title: String {
        switch self {
        case .generalFitness: String(localized: "General fitness")
        case .strength: String(localized: "Strength")
        case .muscleGrowth: String(localized: "Muscle growth")
        case .endurance: String(localized: "Endurance")
        case .mobility: String(localized: "Mobility")
        case .returnToExercise: String(localized: "Return to exercise")
        case .fiveK: String(localized: "5K preparation")
        }
    }
}

enum TrainingPlanDuration: Codable, Hashable, Sendable {
    case ongoing
    case days(Int)
    /// Compatibility with plans saved before fixed durations used a day count.
    case endsOn(TrainingDay)

    var endDay: TrainingDay? {
        if case .endsOn(let day) = self { return day }
        return nil
    }

    var dayCount: Int? {
        if case .days(let count) = self { return count }
        return nil
    }

    func dayBased(startingOn start: TrainingDay, calendar: Calendar) -> Self {
        guard let endDay else { return self }
        let distance = endDay.days(since: start, calendar: calendar)
        return .days(max(1, distance + 1))
    }
}

/// What the generator works from.
struct ProgramInputs: Codable, Hashable, Sendable {
    var benchmark: BenchmarkResult
    var equipment: Set<Equipment>
    var dailyGoalMinutes: Int
    /// Training days per week, 3…6.
    var daysPerWeek: Int = 4
    var goal: TrainingGoal = .generalFitness
    var lowImpact: Bool = false
    var lowSpinalLoad: Bool = false

    init(benchmark: BenchmarkResult, equipment: Set<Equipment>, dailyGoalMinutes: Int,
         daysPerWeek: Int = 4, goal: TrainingGoal = .generalFitness,
         lowImpact: Bool = false, lowSpinalLoad: Bool = false) {
        self.benchmark = benchmark
        self.equipment = equipment
        self.dailyGoalMinutes = dailyGoalMinutes
        self.daysPerWeek = daysPerWeek
        self.goal = goal
        self.lowImpact = lowImpact
        self.lowSpinalLoad = lowSpinalLoad
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            benchmark: try container.decode(BenchmarkResult.self, forKey: .benchmark),
            equipment: try container.decode(Set<Equipment>.self, forKey: .equipment),
            dailyGoalMinutes: try container.decode(Int.self, forKey: .dailyGoalMinutes),
            daysPerWeek: try container.decodeIfPresent(Int.self, forKey: .daysPerWeek) ?? 4,
            goal: try container.decodeIfPresent(TrainingGoal.self, forKey: .goal) ?? .generalFitness,
            lowImpact: try container.decodeIfPresent(Bool.self, forKey: .lowImpact) ?? false,
            lowSpinalLoad: try container.decodeIfPresent(Bool.self, forKey: .lowSpinalLoad) ?? false
        )
    }
}
