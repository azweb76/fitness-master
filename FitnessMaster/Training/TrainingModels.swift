import Foundation

enum UnitSystem: String, Codable, CaseIterable, Hashable, Sendable {
    case imperial, metric

    var weightUnit: String { self == .imperial ? "lb" : "kg" }
    var distanceUnit: String { self == .imperial ? "mi" : "km" }
    /// Default weight step for progression and the weight stepper.
    var weightIncrement: Double { self == .imperial ? 5 : 2.5 }

    static let metersPerMile = 1609.344

    /// Distance as shown to the person (miles or km).
    func displayDistance(meters: Double) -> Double {
        self == .imperial ? meters / Self.metersPerMile : meters / 1000
    }

    func meters(fromDisplay value: Double) -> Double {
        self == .imperial ? value * Self.metersPerMile : value * 1000
    }
}

struct TrainingProfile: Codable, Hashable, Sendable {
    var equipment: Set<Equipment> = [.dumbbells]
    var daysPerWeek: Int = 4
    var units: UnitSystem = .imperial
}

/// A finished workout as saved on device.
struct CompletedWorkout: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    /// Set when the workout came from the program.
    var programSessionID: UUID?
    var kind: SessionKind?
    var title: String
    var summary: WorkoutSummary
    var log: [LoggedSet]

    var date: Date { summary.startedAt }
    var minutes: Double { Double(summary.activeSeconds) / 60 }
}

/// Everything FitnessMaster keeps on device, saved as one JSON file.
struct TrainingData: Codable, Hashable, Sendable {
    var hasCompletedOnboarding = false
    var profile = TrainingProfile()
    var benchmarks: [BenchmarkResult] = []
    var program: Program?
    var programStartedAt: Date?
    var workouts: [CompletedWorkout] = []

    var baselineBenchmark: BenchmarkResult? { benchmarks.min { $0.date < $1.date } }
    var latestBenchmark: BenchmarkResult? { benchmarks.max { $0.date < $1.date } }
}

/// A workout recorded by another app (Apple Workout app, Watch, …) and read from Apple Health.
/// Not stored by FitnessMaster; re-read from Health on refresh.
struct ExternalWorkout: Codable, Hashable, Identifiable, Sendable {
    /// HealthKit sample UUID.
    var id: UUID
    var activityName: String
    var symbol: String
    var sourceName: String
    var startDate: Date
    var endDate: Date
    var durationSeconds: TimeInterval
    var distanceMeters: Double?
    var activeCalories: Double?

    var minutes: Double { durationSeconds / 60 }
}

/// One row in a merged workout history.
enum HistoryEntry: Identifiable, Hashable, Sendable {
    case app(CompletedWorkout)
    case health(ExternalWorkout)

    var id: UUID {
        switch self {
        case .app(let workout): return workout.id
        case .health(let workout): return workout.id
        }
    }

    var date: Date {
        switch self {
        case .app(let workout): return workout.date
        case .health(let workout): return workout.startDate
        }
    }

    var minutes: Double {
        switch self {
        case .app(let workout): return workout.minutes
        case .health(let workout): return workout.minutes
        }
    }
}
