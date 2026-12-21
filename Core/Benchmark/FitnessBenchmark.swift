import Foundation

/// The four areas the Phase 1 benchmark scores. Each maps to one test.
enum FitnessArea: String, Codable, CaseIterable, Hashable, Sendable {
    case pushStrength
    case coreEndurance
    case legStrength
    case cardioBase

    var title: String {
        switch self {
        case .pushStrength: return "Push strength"
        case .coreEndurance: return "Core endurance"
        case .legStrength: return "Leg strength"
        case .cardioBase: return "Cardio base"
        }
    }
}

/// One benchmark test, run through the WorkoutEngine like any other workout.
enum BenchmarkTest: String, Codable, CaseIterable, Hashable, Sendable {
    /// Max push-ups, good form, no time limit.
    case pushUps
    /// Plank hold for as long as possible.
    case plank
    /// Bodyweight squats in 60 seconds.
    case squats60
    /// Distance covered in 12 minutes of running/walking (metres).
    case runWalk12

    var area: FitnessArea {
        switch self {
        case .pushUps: return .pushStrength
        case .plank: return .coreEndurance
        case .squats60: return .legStrength
        case .runWalk12: return .cardioBase
        }
    }

    var exerciseID: String {
        switch self {
        case .pushUps: return ExerciseLibrary.ID.pushUp
        case .plank: return ExerciseLibrary.ID.plank
        case .squats60: return ExerciseLibrary.ID.airSquat
        case .runWalk12: return ExerciseLibrary.ID.easyRun
        }
    }

    func matches(exerciseID: String, target: SetTarget) -> Bool {
        guard self.target == target else { return false }
        if self.exerciseID == exerciseID { return true }
        return self == .runWalk12 && [ExerciseLibrary.ID.briskWalk, ExerciseLibrary.ID.runWalkTest].contains(exerciseID)
    }

    func matches(_ set: LoggedSet) -> Bool {
        !set.skipped && matches(exerciseID: set.exerciseID, target: set.target)
    }

    var target: SetTarget {
        switch self {
        case .pushUps: return .maxReps
        case .plank: return .maxDuration
        case .squats60: return .repsInTime(seconds: 60)
        case .runWalk12: return .duration(seconds: 12 * 60)
        }
    }

    /// Lower bounds for levels 2…5 (level 1 is below the first bound).
    /// General adult norms, deliberately not age/sex adjusted: the app compares Dan to Dan.
    var levelThresholds: [Double] {
        switch self {
        case .pushUps: return [5, 15, 25, 40]            // reps
        case .plank: return [30, 60, 90, 150]            // seconds
        case .squats60: return [20, 30, 40, 50]          // reps
        case .runWalk12: return [1600, 2000, 2400, 2800] // metres
        }
    }

    /// Level 1…5 for a raw score.
    func level(for value: Double) -> Int {
        1 + levelThresholds.filter { value >= $0 }.count
    }
}

/// Raw scores from one benchmark sitting. Missing values mean the test was skipped.
struct BenchmarkResult: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var date: Date
    var pushUps: Int?
    var plankSeconds: Int?
    var squatsIn60: Int?
    var runWalkMeters: Double?
    /// From HealthKit when allowed; lower is better. Not scored, but counts in re-test comparison.
    var restingHeartRate: Int?
    // An absent marker means measured, including results written by older versions.
    var estimated: Bool?

    var isMeasured: Bool { estimated != true }

    func value(for test: BenchmarkTest) -> Double? {
        switch test {
        case .pushUps: return pushUps.map(Double.init)
        case .plank: return plankSeconds.map(Double.init)
        case .squats60: return squatsIn60.map(Double.init)
        case .runWalk12: return runWalkMeters
        }
    }

    func level(for test: BenchmarkTest) -> Int? {
        value(for: test).map(test.level(for:))
    }

    /// Per-area level; skipped tests are absent.
    var levels: [FitnessArea: Int] {
        var result: [FitnessArea: Int] = [:]
        for test in BenchmarkTest.allCases {
            if let level = level(for: test) { result[test.area] = level }
        }
        return result
    }

    /// Lowest-level areas first (ties keep `FitnessArea` order). Used for weak-area focus.
    var weakAreas: [FitnessArea] {
        let scored = levels
        return FitnessArea.allCases
            .filter { scored[$0] != nil }
            .sorted { (scored[$0] ?? 0) < (scored[$1] ?? 0) }
    }

    var isComplete: Bool { BenchmarkTest.allCases.allSatisfy { value(for: $0) != nil } }
}

/// Before/after comparison for the v1 success metric: a re-test that beats the first on ≥3 of 5.
struct BenchmarkComparison: Hashable, Sendable {
    let improved: Int
    let compared: Int

    init(baseline: BenchmarkResult, retest: BenchmarkResult) {
        guard baseline.isMeasured, retest.isMeasured else {
            self.improved = 0
            self.compared = 0
            return
        }
        var improved = 0
        var compared = 0
        for test in BenchmarkTest.allCases {
            if let before = baseline.value(for: test), let after = retest.value(for: test) {
                compared += 1
                if after > before { improved += 1 }
            }
        }
        if let before = baseline.restingHeartRate, let after = retest.restingHeartRate {
            compared += 1
            if after < before { improved += 1 }
        }
        self.improved = improved
        self.compared = compared
    }

    static let successThreshold = 3

    var meetsSuccessMetric: Bool { improved >= Self.successThreshold }
}

enum FitnessBenchmark {
    /// The benchmark as a runnable workout: short warm-up, then the four tests with full recovery.
    static func plan() -> WorkoutPlan {
        WorkoutPlan(title: "Fitness benchmark", blocks: [
            PlannedBlock("jumping-jacks", section: .warmUp, sets: [PlannedSet(.duration(seconds: 60), recovery: .rest(15))]),
            PlannedBlock("worlds-greatest-stretch", section: .warmUp, sets: [PlannedSet(.duration(seconds: 60), recovery: .rest(30))]),
            PlannedBlock(BenchmarkTest.pushUps.exerciseID, sets: [PlannedSet(BenchmarkTest.pushUps.target, recovery: .rest(120))]),
            PlannedBlock(BenchmarkTest.plank.exerciseID, sets: [PlannedSet(BenchmarkTest.plank.target, recovery: .rest(120))]),
            PlannedBlock(BenchmarkTest.squats60.exerciseID, sets: [PlannedSet(BenchmarkTest.squats60.target, recovery: .rest(180))]),
            PlannedBlock(BenchmarkTest.runWalk12.exerciseID, sets: [PlannedSet(BenchmarkTest.runWalk12.target)]),
        ])
    }

    /// Keep the test target while choosing the reusable movement for this benchmark.
    static func configureCardio(in plan: WorkoutPlan, walkOnly: Bool) -> WorkoutPlan {
        var configured = plan
        for index in configured.blocks.indices where configured.blocks[index].section == .main {
            let block = configured.blocks[index]
            if block.sets.contains(where: { BenchmarkTest.runWalk12.matches(exerciseID: block.exerciseID, target: $0.target) }) {
                configured.blocks[index].exerciseID = walkOnly ? ExerciseLibrary.ID.briskWalk : ExerciseLibrary.ID.easyRun
            }
        }
        return configured
    }

    /// Reads test scores out of a finished benchmark workout. The 12-minute distance comes
    /// from the person (or HealthKit) because the engine doesn't measure distance.
    static func result(
        from log: [LoggedSet], date: Date, runWalkMeters: Double?, restingHeartRate: Int? = nil
    ) -> BenchmarkResult {
        func entry(_ test: BenchmarkTest) -> SetResult? {
            log.last(where: test.matches)?.result
        }
        return BenchmarkResult(
            date: date,
            pushUps: entry(.pushUps)?.reps,
            plankSeconds: entry(.plank)?.durationSeconds,
            squatsIn60: entry(.squats60)?.reps,
            runWalkMeters: entry(.runWalk12) == nil ? nil : runWalkMeters,
            restingHeartRate: restingHeartRate
        )
    }
}
