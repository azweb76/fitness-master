import Foundation

enum SiriTrainingLocations {
    static func settingsSummary(_ profile: TrainingProfile) -> String {
        var settings = [
            String(localized: "Training goal: \(profile.goal.title)"),
            String(localized: "Preferred workout days per week: \(profile.daysPerWeek)"),
            String(localized: "Units: \(profile.units.weightUnit), \(profile.units.distanceUnit)"),
            profile.lowImpact ? String(localized: "Low impact only: on") : String(localized: "Low impact only: off"),
            profile.lowSpinalLoad ? String(localized: "Prefer lower spinal load: on") : String(localized: "Prefer lower spinal load: off"),
        ]
        if let minutes = profile.planMinutes {
            settings.append(String(localized: "Preferred workout length: \(minutes) minutes"))
        }
        if let days = profile.planDuration?.dayCount {
            settings.append(String(localized: "Preferred plan length: \(days) days"))
        }
        return settings.joined(separator: "\n")
    }

    static func draftingContext(_ profile: TrainingProfile, library: ExerciseLibrary = .bundled) -> String {
        let locations = profile.equipmentLocations.map { location in
            let equipment = AITrainingDraft.equipmentDescription(location.equipment)
            let activities = AITrainingDraft.eligibleExercises(at: location, profile: profile, library: library)
                .filter { ZoneTwo.candidates.contains($0.id) }.map(\.name)
            let available = activities.isEmpty ? String(localized: "None available") : activities.joined(separator: ", ")
            return String(localized: "\(location.displayName): \(equipment). Eligible Zone 2 activities: \(available).")
        }
        let zoneTwoMinutes = AITrainingDraft.ZoneTwoWorkout.minutesRange
        let format = String(localized: "Built-in Zone 2 cardio takes \(zoneTwoMinutes.lowerBound)–\(zoneTwoMinutes.upperBound) total minutes. Use a steady cardio block for shorter workouts or workouts that also include strength.")
        return ([String(localized: "Selected equipment location: \(profile.defaultEquipmentLocation.displayName)")]
                + locations + [settingsSummary(profile), format]).joined(separator: "\n")
    }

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
