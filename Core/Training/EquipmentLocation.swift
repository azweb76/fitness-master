import Foundation

struct EquipmentLocation: Identifiable, Codable, Hashable, Sendable {
    static let homeID = "home"

    let id: String
    var name: String
    var equipment: Set<Equipment>

    var isCustom: Bool { UUID(uuidString: id) != nil }

    var displayName: String {
        switch id {
        case Self.homeID: String(localized: "Home")
        case "gym": String(localized: "Gym")
        case "travel": String(localized: "Travel")
        case "outdoors": String(localized: "Outdoors")
        default: name
        }
    }

    static func presets(homeEquipment: Set<Equipment>) -> [Self] {
        [
            Self(id: homeID, name: "", equipment: homeEquipment),
            Self(id: "gym", name: "", equipment: [.gym]),
            Self(id: "travel", name: "", equipment: []),
            Self(id: "outdoors", name: "", equipment: [])
        ]
    }
}
