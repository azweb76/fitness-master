import Foundation

enum SiriTrainingLocations {
    static func resolve(_ requested: [String], profile: TrainingProfile) -> [EquipmentLocation]? {
        guard !requested.isEmpty else { return [profile.defaultEquipmentLocation] }
        var locations: [EquipmentLocation] = []
        for name in requested {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let matches = profile.equipmentLocations.filter { location in
                location.id == name || location.name.localizedCaseInsensitiveCompare(name) == .orderedSame ||
                    location.displayName.localizedCaseInsensitiveCompare(name) == .orderedSame
            }
            guard matches.count == 1, let location = matches.first else { return nil }
            if !locations.contains(where: { $0.id == location.id }) { locations.append(location) }
        }
        return locations
    }
}
