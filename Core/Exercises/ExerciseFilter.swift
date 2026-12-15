import Foundation

/// Search and filters for the Add Exercise picker.
struct ExerciseFilter: Hashable, Sendable {
    var search = ""
    var muscle: Muscle?
    var kind: ExerciseKind?
    /// Only exercises the person's equipment allows.
    var myEquipmentOnly = false

    var isActive: Bool { muscle != nil || kind != nil || myEquipmentOnly }

    func matches(_ exercise: Exercise, equipment: Set<Equipment>) -> Bool {
        if myEquipmentOnly, !exercise.isAvailable(with: equipment) { return false }
        if let kind, exercise.kind != kind { return false }
        if let muscle, !ExerciseFilter.primaryMuscles(of: exercise).contains(muscle) { return false }
        let query = search.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let haystack = [exercise.name, FormGuides.guide(for: exercise.id)?.works ?? ""].joined(separator: " ")
            return query.split(separator: " ").allSatisfy { haystack.localizedCaseInsensitiveContains($0) }
        }
        return true
    }

    /// Muscles an exercise mainly works (a full set on the muscle map).
    static func primaryMuscles(of exercise: Exercise) -> Set<Muscle> {
        Set(MuscleMap.muscles(for: exercise).filter { $0.value >= 1 }.keys)
    }

    /// Exercise IDs from the newest workouts first, each once.
    static func recentIDs(in workouts: [CompletedWorkout], limit: Int = 8) -> [String] {
        var seen = Set<String>()
        var ids: [String] = []
        for workout in workouts.sorted(by: { $0.date > $1.date }) {
            for set in workout.log where !set.skipped && seen.insert(set.exerciseID).inserted {
                ids.append(set.exerciseID)
                if ids.count == limit { return ids }
            }
        }
        return ids
    }

    /// A starting item for the picker: 3 × 10 (or holds / cardio time), with the weight found by the
    /// weight finder or last used.
    static func startingItem(for exercise: Exercise, workingWeight: Double?, lastWeight: Double?) -> CustomItem {
        var item = CustomItem(exercise: exercise)
        if exercise.isWeighted { item.weight = workingWeight ?? lastWeight }
        return item
    }
}
