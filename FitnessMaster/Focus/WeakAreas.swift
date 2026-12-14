import Foundation

extension MovementPattern {
    /// The benchmark area a movement trains, if any.
    var area: FitnessArea? {
        switch self {
        case .push: return .pushStrength
        case .squat, .lunge, .hinge: return .legStrength
        case .core: return .coreEndurance
        case .locomotion, .conditioning: return .cardioBase
        case .pull, .mobility: return nil
        }
    }
}

/// Ranks areas to work on from the latest benchmark and recently missed targets.
struct WeakAreaAnalyzer: Sendable {
    var library: ExerciseLibrary = .bundled
    /// How far back missed sets count.
    var windowDays = 14

    struct AreaScore: Hashable, Sendable {
        var area: FitnessArea
        /// Benchmark level adjusted down by recent misses; lower = weaker.
        var score: Double
        var level: Int?
        var missedSets: Int
        var totalSets: Int
    }

    /// Weakest first. Areas without a benchmark level start at 3.
    func rank(benchmark: BenchmarkResult?, workouts: [CompletedWorkout], now: Date) -> [AreaScore] {
        let cutoff = now.addingTimeInterval(-TimeInterval(windowDays) * 86_400)
        var missed: [FitnessArea: Int] = [:]
        var total: [FitnessArea: Int] = [:]
        for workout in workouts where workout.date >= cutoff {
            for set in workout.log {
                guard let area = library.exercise(id: set.exerciseID)?.pattern.area else { continue }
                total[area, default: 0] += 1
                if Self.missedTarget(set) { missed[area, default: 0] += 1 }
            }
        }
        let levels = benchmark?.levels ?? [:]
        return FitnessArea.allCases.map { area in
            let level = levels[area]
            let sets = total[area] ?? 0
            let misses = missed[area] ?? 0
            let missRate = sets > 0 ? Double(misses) / Double(sets) : 0
            return AreaScore(area: area, score: Double(level ?? 3) - 2 * missRate,
                             level: level, missedSets: misses, totalSets: sets)
        }
        .sorted { $0.score == $1.score ? $0.area.sortIndex < $1.area.sortIndex : $0.score < $1.score }
    }

    /// Skipped, or fewer reps / less time than planned.
    static func missedTarget(_ set: LoggedSet) -> Bool {
        if set.skipped { return true }
        switch set.target {
        case .reps(let target): return (set.result?.reps ?? 0) < target
        case .duration(let seconds): return (set.result?.durationSeconds ?? 0) < seconds
        case .maxReps, .maxDuration, .repsInTime: return false
        }
    }
}

extension FitnessArea {
    var sortIndex: Int { FitnessArea.allCases.firstIndex(of: self) ?? 0 }
}

/// Short sessions (~12 min) aimed at one area.
enum FocusSessions {
    static func plan(for area: FitnessArea, level: Int, equipment: Set<Equipment>) -> WorkoutPlan {
        let level = min(max(level, 1), 5)
        let dumbbells = equipment.contains(.dumbbells) || equipment.contains(.gym)
        let reps = [6, 8, 10, 12, 15][level - 1]
        let blocks: [PlannedBlock]
        switch area {
        case .pushStrength:
            blocks = [
                .straightSets(level <= 2 ? "incline-push-up" : ExerciseLibrary.ID.pushUp, count: 4,
                              target: .reps(reps), recovery: .rest(60)),
                dumbbells
                    ? .straightSets("db-shoulder-press", count: 3, target: .reps(10), recovery: .rest(60))
                    : .straightSets("incline-push-up", count: 2, target: .maxReps, recovery: .rest(60)),
            ]
        case .coreEndurance:
            let hold = [20, 30, 45, 60, 75][level - 1]
            blocks = [
                .straightSets(ExerciseLibrary.ID.plank, count: 3, target: .duration(seconds: hold), recovery: .rest(30)),
                .straightSets("side-plank", count: 2, target: .duration(seconds: hold / 2), recovery: .rest(20)),
                .straightSets("dead-bug", count: 2, target: .reps(10), recovery: .rest(30)),
            ]
        case .legStrength:
            blocks = [
                .straightSets(dumbbells ? "goblet-squat" : ExerciseLibrary.ID.airSquat, count: 3,
                              target: .reps(reps + 2), recovery: .rest(60)),
                .straightSets(dumbbells ? "db-split-squat" : "reverse-lunge", count: 2, target: .reps(reps), recovery: .rest(45)),
                .straightSets("glute-bridge", count: 2, target: .reps(15), recovery: .rest(30)),
            ]
        case .cardioBase:
            let run = [45, 60, 90, 120, 180][level - 1]
            let walk = [90, 90, 60, 60, 60][level - 1]
            blocks = [
                PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .warmUp, sets: [PlannedSet(.duration(seconds: 180))]),
                .straightSets(ExerciseLibrary.ID.easyRun, count: max(480 / (run + walk), 2),
                              target: .duration(seconds: run), recovery: .walk(walk)),
            ]
        }
        return WorkoutPlan(title: "Focus · \(area.title)", blocks: blocks)
    }
}

/// Re-test every four weeks.
enum RetestSchedule {
    static let intervalDays = 28

    enum Status: Hashable, Sendable {
        case notTaken
        case upcoming(daysLeft: Int)
        case due(daysOver: Int)
    }

    static func status(lastBenchmark: Date?, now: Date, calendar: Calendar = .current) -> Status {
        guard let last = lastBenchmark else { return .notTaken }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        return days >= intervalDays ? .due(daysOver: days - intervalDays) : .upcoming(daysLeft: intervalDays - days)
    }
}
