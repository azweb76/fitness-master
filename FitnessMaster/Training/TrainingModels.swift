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
