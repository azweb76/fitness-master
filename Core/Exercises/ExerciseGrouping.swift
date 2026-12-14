import Foundation

/// How the exercise list is grouped: by what you need (bodyweight / dumbbells / gym) or by type.
enum EquipmentGroup: String, CaseIterable, Hashable, Sendable {
    case bodyweight, dumbbells, gym

    var title: String {
        switch self {
        case .bodyweight: return "Bodyweight"
        case .dumbbells: return "Dumbbells"
        case .gym: return "Gym"
        }
    }

    var symbol: String {
        switch self {
        case .bodyweight: return "figure.strengthtraining.functional"
        case .dumbbells: return "dumbbell"
        case .gym: return "figure.strengthtraining.traditional"
        }
    }

    /// Gym wins over dumbbells: a lift that needs a gym is filed under Gym.
    init(_ exercise: Exercise) {
        if exercise.equipment.contains(.gym) || exercise.equipment.contains(.pullUpBar) {
            self = .gym
        } else if exercise.equipment.isEmpty {
            self = .bodyweight
        } else {
            self = .dumbbells
        }
    }
}

extension ExerciseLibrary {
    /// Non-empty groups in order, each sorted by type (strength, cardio, mobility) then name.
    func groupedByEquipment() -> [(group: EquipmentGroup, exercises: [Exercise])] {
        let kindOrder = Dictionary(uniqueKeysWithValues: ExerciseKind.allCases.enumerated().map { ($1, $0) })
        return EquipmentGroup.allCases.compactMap { group in
            let items = exercises.filter { EquipmentGroup($0) == group }
                .sorted { (kindOrder[$0.kind] ?? 0, $0.name) < (kindOrder[$1.kind] ?? 0, $1.name) }
            return items.isEmpty ? nil : (group, items)
        }
    }
}
