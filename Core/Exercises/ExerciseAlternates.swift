import Foundation

/// Other exercises for the same muscle that a location's equipment allows.
enum ExerciseAlternates {
    /// The muscles an exercise works most: its main ones, or its supporting ones when it has no main muscle.
    static func targetMuscles(of exercise: Exercise) -> Set<Muscle> {
        let shares = MuscleMap.muscles(for: exercise)
        guard let most = shares.values.max() else { return [] }
        return Set(shares.filter { $0.value == most }.keys)
    }

    /// The closest matches first. Leaves out moves the person's sore spots and low-impact or spinal-load settings rule out.
    static func exercises(for exercise: Exercise, equipment: Set<Equipment>, profile: TrainingProfile,
                          library: ExerciseLibrary = .bundled) -> [Exercise] {
        let targets = targetMuscles(of: exercise)
        let shares = MuscleMap.muscles(for: exercise)
        func score(_ candidate: Exercise) -> Double {
            let theirs = MuscleMap.muscles(for: candidate)
            let different = Set(shares.keys).union(theirs.keys)
                .reduce(0) { $0 + abs(shares[$1, default: 0] - theirs[$1, default: 0]) }
            return (candidate.pattern == exercise.pattern ? 1 : 0) + (candidate.metric == exercise.metric ? 0.5 : 0) - different
        }
        return library.available(with: equipment)
            .filter { candidate in
                candidate.id != exercise.id && candidate.kind == exercise.kind
                    && !targetMuscles(of: candidate).isDisjoint(with: targets)
                    && !(profile.lowImpact && LowImpact.isHighImpact(candidate.id))
                    && !(profile.lowSpinalLoad && LowSpinalLoad.isHigherLoad(candidate.id))
                    && JointLoad.spots(for: candidate).isDisjoint(with: profile.soreSpots)
            }
            .map { (exercise: $0, score: score($0)) }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.exercise.name < $1.exercise.name }
            .map(\.exercise)
    }
}
