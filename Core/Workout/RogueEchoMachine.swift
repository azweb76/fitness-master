enum RogueEchoMachine: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case bike, ski, rower

    var id: Self { self }

    var equipment: Equipment {
        switch self {
        case .bike: .rogueEchoBike
        case .ski: .rogueEchoSki
        case .rower: .rogueEchoRower
        }
    }

    var exerciseID: String {
        switch self {
        case .bike: "echo-airbike"
        case .ski: "echo-ski-trainer"
        case .rower: "echo-rower"
        }
    }

    var exerciseName: String {
        switch self {
        case .bike: "Echo Airbike"
        case .ski: "Echo Ski Trainer"
        case .rower: "Echo Rower"
        }
    }

    var genericExerciseID: String {
        switch self {
        case .bike: "air-bike"
        case .ski: "ski-trainer"
        case .rower: "rowing-machine"
        }
    }

    static func forExercise(_ exerciseID: String) -> Self? {
        allCases.first { $0.exerciseID == exerciseID }
    }

    static func required(for exerciseID: String, equipment: Set<Equipment>) -> Self? {
        guard let machine = forExercise(exerciseID), equipment.contains(machine.equipment) else { return nil }
        return machine
    }
}
