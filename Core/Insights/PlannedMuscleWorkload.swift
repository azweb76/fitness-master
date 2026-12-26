import Foundation

struct PlannedMuscleWorkload {
    let sets: [Muscle: Double]
    private let setsByExercise: [Muscle: [String: Double]]

    init(workout: WorkoutPlan, library: ExerciseLibrary = .bundled) {
        var totals: [Muscle: Double] = [:]
        var contributions: [Muscle: [String: Double]] = [:]
        for block in workout.blocks where block.section == .main && !block.sets.isEmpty {
            guard let exercise = library.exercise(id: block.exerciseID), exercise.kind != .mobility else { continue }
            for (muscle, share) in MuscleMap.muscles(for: exercise) {
                let count = share * Double(block.sets.count)
                totals[muscle, default: 0] += count
                contributions[muscle, default: [:]][exercise.id, default: 0] += count
            }
        }
        sets = totals
        setsByExercise = contributions
    }

    /// Average across the rotation. Each weekday contributes one workout per week.
    init(plan: CustomTrainingPlan, workouts: [CustomWorkout], library: ExerciseLibrary = .bundled) {
        var totals: [Muscle: Double] = [:]
        var contributions: [Muscle: [String: Double]] = [:]
        for day in plan.trainingDays.sorted() {
            let rotation = plan.weekdays[day, default: []].compactMap { $0.workout(in: workouts) }
            for workout in rotation {
                let workload = Self(workout: workout, library: library)
                for (muscle, count) in workload.sets {
                    totals[muscle, default: 0] += count / Double(rotation.count)
                    for (exerciseID, exerciseSets) in workload.setsByExercise[muscle, default: [:]] {
                        contributions[muscle, default: [:]][exerciseID, default: 0] += exerciseSets / Double(rotation.count)
                    }
                }
            }
        }
        sets = totals
        setsByExercise = contributions
    }

    var ranked: [(muscle: Muscle, sets: Double)] {
        sets.map { ($0.key, $0.value) }.sorted { lhs, rhs in
            lhs.sets == rhs.sets ? lhs.muscle.rawValue < rhs.muscle.rawValue : lhs.sets > rhs.sets
        }
    }

    func muscles(over threshold: Int) -> Set<Muscle> {
        Set(sets.keys.filter { sets[$0, default: 0] > Double(threshold) })
    }

    func contributions(to muscle: Muscle) -> [(exerciseID: String, sets: Double)] {
        setsByExercise[muscle, default: [:]].map { ($0.key, $0.value) }.sorted { lhs, rhs in
            lhs.sets == rhs.sets ? lhs.exerciseID < rhs.exerciseID : lhs.sets > rhs.sets
        }
    }
}

enum DeltoidRegion {
    case front, side, rear

    /// Qualitative emphasis for catalog movements, independent of the whole-shoulder set total.
    /// Raise variations: PMID 32824894. Dumbbell presses and raises: PMID 33312291.
    /// Rear lateral raise: ACE Dynamite Delts EMG study.
    static func emphasis(for exerciseID: String) -> [Self] {
        switch exerciseID {
        case "db-front-raise", "barbell-bench-press", "db-bench-press", "db-incline-press",
             "db-floor-press", "machine-chest-press", "band-chest-press", "push-up", "pike-push-up": [.front]
        case "db-lateral-raise": [.side]
        case "db-rear-delt-fly", "cable-face-pull", "band-face-pull": [.rear]
        case "db-shoulder-press", "machine-shoulder-press": [.front, .side]
        default: []
        }
    }
}
