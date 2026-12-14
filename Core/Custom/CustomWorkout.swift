import Foundation

/// One exercise in a workout the person built: sets of reps or a time, with rest after each set.
struct CustomItem: Codable, Hashable, Identifiable, Sendable {
    enum Goal: Codable, Hashable, Sendable {
        case reps(Int)
        case seconds(Int)
    }

    var id: UUID = UUID()
    var exerciseID: String
    var sets: Int
    var goal: Goal
    var weight: Double?
    var restSeconds: Int

    static let setRange = 1...10
    static let repRange = 1...100
    static let secondsRange = 5...3600
    static let restRange = 0...600

    /// Sensible starting values from the exercise: 3 × 10, or 3 × 30 s holds, its default rest.
    init(exercise: Exercise) {
        exerciseID = exercise.id
        sets = exercise.kind == .cardio ? 1 : 3
        switch (exercise.metric, exercise.kind) {
        case (.reps, _): goal = .reps(10)
        case (.duration, .cardio): goal = .seconds(10 * 60)
        case (.duration, _): goal = .seconds(30)
        }
        restSeconds = exercise.defaultRestSeconds
    }

    init(exerciseID: String, sets: Int, goal: Goal, weight: Double? = nil, restSeconds: Int) {
        self.exerciseID = exerciseID
        self.sets = sets
        self.goal = goal
        self.weight = weight
        self.restSeconds = restSeconds
    }

    /// Values pulled into their allowed ranges.
    var clamped: CustomItem {
        var item = self
        item.sets = sets.clamped(to: Self.setRange)
        switch goal {
        case .reps(let n): item.goal = .reps(n.clamped(to: Self.repRange))
        case .seconds(let n): item.goal = .seconds(n.clamped(to: Self.secondsRange))
        }
        item.restSeconds = restSeconds.clamped(to: Self.restRange)
        if let weight { item.weight = weight > 0 ? weight : nil }
        return item
    }

    var target: SetTarget {
        switch goal {
        case .reps(let n): return .reps(n)
        case .seconds(let n): return .duration(seconds: n)
        }
    }
}

/// A workout the person built from the exercise library. Runs in the same guided workout screen
/// and counts toward the daily goal and streak like any other workout.
struct CustomWorkout: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var name: String
    var items: [CustomItem]
    var updatedAt: Date = Date()

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !items.isEmpty
    }

    /// No rest after the very last set.
    var plan: WorkoutPlan {
        let blocks = items.enumerated().map { index, raw -> PlannedBlock in
            let item = raw.clamped
            var block = PlannedBlock.straightSets(item.exerciseID, count: item.sets, target: item.target,
                                                  weight: item.weight, recovery: .rest(item.restSeconds))
            if index == items.count - 1, !block.sets.isEmpty {
                block.sets[block.sets.count - 1].recovery = .none
            }
            return block
        }
        return WorkoutPlan(id: id, title: name.trimmingCharacters(in: .whitespacesAndNewlines), blocks: blocks)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
