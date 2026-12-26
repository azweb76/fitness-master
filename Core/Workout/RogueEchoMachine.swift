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

    var genericEquipment: Equipment {
        switch self {
        case .bike: .airBike
        case .ski: .skiTrainer
        case .rower: .rower
        }
    }

    var exerciseID: String {
        switch self {
        case .bike: "air-bike"
        case .ski: "ski-trainer"
        case .rower: "rowing-machine"
        }
    }

    static func required(for exerciseID: String, equipment: Set<Equipment>) -> Self? {
        allCases.first { $0.exerciseID == exerciseID && equipment.contains($0.equipment) }
    }
}
