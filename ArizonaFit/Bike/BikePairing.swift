import Foundation

/// The bike's devices this person used last, so a ride finds them on its own. Bluetooth identifiers are local to the
/// phone and are never synced with training data.
struct BikePairing: Equatable {
    enum Role: String {
        case trainer, shifters
    }

    let profileID: UUID
    let role: Role

    private var key: String { "bike.\(profileID).\(role.rawValue)" }

    func device(in defaults: UserDefaults = .standard) -> BluetoothFitnessMachine.Device? {
        guard let saved = defaults.stringArray(forKey: key), saved.count == 2,
              let id = UUID(uuidString: saved[0]) else { return nil }
        return .init(id: id, name: saved[1])
    }

    func save(_ device: BluetoothFitnessMachine.Device, in defaults: UserDefaults = .standard) {
        defaults.set([device.id.uuidString, device.name], forKey: key)
    }

    func forget(in defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }
}

extension BikeResistance {
    private static func key(_ profileID: UUID) -> String { "bike.\(profileID).resistance" }

    static func saved(for profileID: UUID, in defaults: UserDefaults = .standard) -> Int {
        (defaults.object(forKey: key(profileID)) as? Int)?.clamped(to: range) ?? standard
    }

    static func save(_ percent: Int, for profileID: UUID, in defaults: UserDefaults = .standard) {
        defaults.set(percent, forKey: key(profileID))
    }
}
