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

extension BikeCalibration {
    /// The level from before 100% meant "the usual". It's only ever read: what each person had then is their 100% now.
    private static func oldLevel(_ profileID: UUID) -> String { "bike.\(profileID).resistance" }

    /// Where each number is kept, and what it may be.
    private static func fields(_ profileID: UUID) -> [(path: WritableKeyPath<Self, Int>, key: String, range: ClosedRange<Int>)] {
        [(\.level, "bike.\(profileID).level", levels), (\.gearOne, "bike.\(profileID).gearOne", gearOnes),
         (\.shiftSize, "bike.\(profileID).shiftSize", shiftSizes), (\.push, "bike.\(profileID).push", pushes)]
    }

    static func saved(for profileID: UUID, in defaults: UserDefaults = .standard) -> Self {
        var calibration = Self()
        if let old = defaults.object(forKey: oldLevel(profileID)) as? Int { calibration.road = old.clamped(to: 40...150) }
        for field in fields(profileID) {
            if let value = defaults.object(forKey: field.key) as? Int { calibration[keyPath: field.path] = value.clamped(to: field.range) }
        }
        return calibration
    }

    func save(for profileID: UUID, in defaults: UserDefaults = .standard) {
        for field in Self.fields(profileID) { defaults.set(self[keyPath: field.path], forKey: field.key) }
    }
}
