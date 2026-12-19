import Foundation

enum SessionKind: String, Codable, Hashable, Sendable {
    case strengthA, strengthB, cardio, easy, benchmark
    /// A class-style HIIT session (not part of the four-week plan).
    case hiit
    /// Steady Zone 2 cardio (not part of the four-week plan).
    case zoneTwo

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

    var resolvedLevel: ProgramLevel { level ?? .foundations }
}

/// What the generator works from.
struct ProgramInputs: Codable, Hashable, Sendable {
    var benchmark: BenchmarkResult
    var equipment: Set<Equipment>
    var dailyGoalMinutes: Int
    /// Training days per week, 3…6.
    var daysPerWeek: Int = 4
}
