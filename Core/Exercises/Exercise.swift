import Foundation

/// Equipment an exercise needs. Bodyweight exercises need none.
enum Equipment: String, Codable, CaseIterable, Hashable, Sendable {
    case dumbbells
    case bench
    case pullUpBar
    case gym // Retired, retained to decode older equipment inventories.
    case barbell
    case barbellRack
    case kettlebell
    case bands
    case cableMachine
    case legPress
    case legExtensionMachine
    case legCurlMachine
    case chestPressMachine
    case shoulderPressMachine
    case hipAbductionMachine
    case assistedPullUpMachine
    case calfRaiseMachine
    case preacherCurlStation
    case treadmill
    case spinBike
    case airBike
    case rogueEchoBike
    case rower
    case rogueEchoRower
    case skiTrainer
    case rogueEchoSki
    case elliptical
    case stairClimber

    static let inventoryOptions = allCases.filter { $0 != .gym }
    static let strengthMachines: Set<Equipment> = [
        .legPress, .legExtensionMachine, .legCurlMachine, .chestPressMachine, .shoulderPressMachine,
        .hipAbductionMachine, .assistedPullUpMachine, .calfRaiseMachine, .preacherCurlStation,
    ]
    static let cardioMachines: Set<Equipment> = [
        .treadmill, .spinBike, .airBike, .rogueEchoBike, .rower, .rogueEchoRower,
        .skiTrainer, .rogueEchoSki, .elliptical, .stairClimber,
    ]

    var displayName: String {
        switch self {
        case .dumbbells: return "Dumbbells"
        case .bench: return "Bench"
        case .pullUpBar: return "Pull-up bar"
        case .gym: return "Previous gym access"
        case .barbell: return "Barbell"
        case .barbellRack: return "Barbell rack"
        case .kettlebell: return "Kettlebell"
        case .bands: return "Resistance bands"
        case .cableMachine: return "Cable machine"
        case .legPress: return "Leg press"
        case .legExtensionMachine: return "Leg extension machine"
        case .legCurlMachine: return "Leg curl machine"
        case .chestPressMachine: return "Chest press machine"
        case .shoulderPressMachine: return "Shoulder press machine"
        case .hipAbductionMachine: return "Hip abduction machine"
        case .assistedPullUpMachine: return "Assisted pull-up machine"
        case .calfRaiseMachine: return "Calf raise machine"
        case .preacherCurlStation: return "Preacher curl station"
        case .treadmill: return "Treadmill"
        case .spinBike: return "Spin bike"
        case .airBike: return "Air bike"
        case .rogueEchoBike: return "Rogue Echo Bike"
        case .rower: return "Rower"
        case .rogueEchoRower: return "Rogue Echo Rower"
        case .skiTrainer: return "Ski trainer"
        case .rogueEchoSki: return "Rogue Echo SKI"
        case .elliptical: return "Elliptical"
        case .stairClimber: return "Stair climber"
        }
    }

    static func missing(_ required: Set<Equipment>, from owned: Set<Equipment>) -> Set<Equipment> {
        var missing = required.subtracting(owned)
        for machine in RogueEchoMachine.allCases where owned.contains(machine.equipment) {
            missing.remove(machine.genericEquipment)
        }
        return missing
    }
}

enum ExerciseKind: String, Codable, CaseIterable, Hashable, Sendable {
    case strength
    case cardio
    case mobility
}

/// Movement pattern — used later to balance programs and find weak areas.
enum MovementPattern: String, Codable, CaseIterable, Hashable, Sendable {
    case push
    case pull
    case squat
    case hinge
    case lunge
    case core
    case locomotion
    case conditioning
    case mobility
}

/// How a set of this exercise is measured.
enum ExerciseMetric: String, Codable, Hashable, Sendable {
    /// Count reps (push-ups, goblet squats).
    case reps
    /// Hold or move for a time (plank, run interval).
    case duration
}

struct Exercise: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    /// SF Symbol name.
    let symbol: String
    let kind: ExerciseKind
    let pattern: MovementPattern
    /// Empty means bodyweight.
    let equipment: Set<Equipment>
    let metric: ExerciseMetric
    /// True when a load (weight) is logged with each set.
    let isWeighted: Bool
    /// Short how-to cues, one per line.
    let cues: [String]
    let defaultRestSeconds: Int

    var isBodyweight: Bool { equipment.isEmpty }

    func displayName(with owned: Set<Equipment>) -> String {
        RogueEchoMachine.required(for: id, equipment: owned)?.equipment.displayName ?? name
    }

    /// True when everything this exercise needs is in `owned`.
    func isAvailable(with owned: Set<Equipment>) -> Bool {
        Equipment.missing(equipment, from: owned).isEmpty
    }
}
