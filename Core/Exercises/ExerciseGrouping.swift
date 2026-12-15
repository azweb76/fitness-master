import Foundation

/// How the exercise list is grouped: by what you need, or by type.
enum EquipmentGroup: String, CaseIterable, Hashable, Sendable {
    case bodyweight, dumbbells, barbell, kettlebell, bands, gym

    var title: String {
        switch self {
        case .bodyweight: return "Bodyweight"
        case .dumbbells: return "Dumbbells"
        case .barbell: return "Barbell"
        case .kettlebell: return "Kettlebell"
        case .bands: return "Resistance bands"
        case .gym: return "Gym"
        }
    }

    var symbol: String {
        switch self {
        case .bodyweight: return "figure.strengthtraining.functional"
        case .dumbbells: return "dumbbell"
        case .barbell: return "figure.strengthtraining.traditional"
        case .kettlebell: return "figure.strengthtraining.functional"
        case .bands: return "figure.flexibility"
        case .gym: return "figure.strengthtraining.traditional"
        }
    }

    /// The most specialised piece of kit decides the group: gym (machines, racks, pull-up bar),
    /// then barbell, kettlebell, bands, dumbbells. A bench on its own counts as bodyweight.
    init(_ exercise: Exercise) {
        let gear = exercise.equipment
        if gear.contains(.gym) || gear.contains(.pullUpBar) {
            self = .gym
        } else if gear.contains(.barbell) {
            self = .barbell
        } else if gear.contains(.kettlebell) {
            self = .kettlebell
        } else if gear.contains(.bands) {
            self = .bands
        } else if gear.contains(.dumbbells) {
            self = .dumbbells
        } else {
            self = .bodyweight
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
