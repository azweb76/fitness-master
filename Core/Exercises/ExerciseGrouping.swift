import Foundation

/// How the exercise list is grouped: by what you need, or by type.
enum EquipmentGroup: String, CaseIterable, Hashable, Sendable {
    case bodyweight, dumbbells, barbell, kettlebell, bands, cableMachine, cardioMachines, strengthMachines, pullUpBar
    case dipStation, suspensionStraps, weightPlates

    var title: String {
        switch self {
        case .bodyweight: return "Bodyweight"
        case .dumbbells: return "Dumbbells"
        case .barbell: return "Barbell"
        case .kettlebell: return "Kettlebell"
        case .bands: return "Resistance bands"
        case .cableMachine: return "Cable machine"
        case .cardioMachines: return "Cardio machines"
        case .strengthMachines: return "Strength machines"
        case .pullUpBar: return "Pull-up bar"
        case .dipStation: return "Dip station"
        case .suspensionStraps: return "Suspension straps"
        case .weightPlates: return "Weight plates"
        }
    }

    var symbol: String {
        switch self {
        case .bodyweight: return "figure.strengthtraining.functional"
        case .dumbbells: return "dumbbell"
        case .barbell: return "figure.strengthtraining.traditional"
        case .kettlebell: return "figure.strengthtraining.functional"
        case .bands: return "figure.flexibility"
        case .cableMachine: return "figure.strengthtraining.functional"
        case .cardioMachines: return "figure.indoor.cycle"
        case .strengthMachines, .pullUpBar, .dipStation, .suspensionStraps, .weightPlates: return "figure.strengthtraining.traditional"
        }
    }

    /// The most specialized piece of equipment decides the group. A bench by itself counts as bodyweight.
    init(_ exercise: Exercise) {
        let gear = exercise.equipment
        if !gear.isDisjoint(with: Equipment.strengthMachines) {
            self = .strengthMachines
        } else if gear.contains(.pullUpBar) {
            self = .pullUpBar
        } else if gear.contains(.dipStation) {
            self = .dipStation
        } else if gear.contains(.cableMachine) {
            self = .cableMachine
        } else if !gear.isDisjoint(with: Equipment.cardioMachines) {
            self = .cardioMachines
        } else if gear.contains(.barbell) {
            self = .barbell
        } else if gear.contains(.kettlebell) {
            self = .kettlebell
        } else if gear.contains(.bands) {
            self = .bands
        } else if gear.contains(.dumbbells) {
            self = .dumbbells
        } else if gear.contains(.suspensionStraps) {
            self = .suspensionStraps
        } else if gear.contains(.weightPlates) {
            self = .weightPlates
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
