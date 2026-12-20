import Foundation

struct WorkoutEquipmentSource: Codable, Hashable {
    let plan: WorkoutPlan
    let targets: ProgramWorkoutTargets?
    let indoors: Bool
}

extension AppModel {
    func presentEquipmentWorkout(_ original: ActiveWorkoutRequest, indoors: Bool = false, minutes: Int? = nil) {
        var request = original
        request.equipmentSource = WorkoutEquipmentSource(plan: request.plan, targets: request.programTargets, indoors: indoors)
        applyEquipment(training.profile.defaultEquipmentLocation, to: &request)
        if let minutes {
            if !request.applyDuration(minutes) { request.unavailableDurationMinutes = minutes }
            request.skipPreview = false
        }
        activeWorkout = request
    }

    func selectWorkoutEquipment(_ locationID: String, requestID: UUID) -> ActiveWorkoutRequest? {
        guard var request = activeWorkout, request.id == requestID, request.equipmentSource != nil,
              let location = training.profile.equipmentLocation(locationID) else { return nil }
        let minutes = request.unavailableDurationMinutes ?? request.durationSelection?.selectedMinutes
        applyEquipment(location, to: &request)
        if let minutes, !request.applyDuration(minutes) { request.unavailableDurationMinutes = minutes }
        activeWorkout = request
        return request
    }

    private func applyEquipment(_ location: EquipmentLocation, to request: inout ActiveWorkoutRequest) {
        guard let source = request.equipmentSource else { return }
        let familiar = Set(training.data.workouts.flatMap { $0.log.filter { !$0.skipped }.map(\.exerciseID) })
        let adapted = EquipmentPrescription(plan: source.plan, targets: source.targets, profile: training.profile,
                                            equipment: location.equipment, indoors: source.indoors, familiar: familiar)
        request.plan = adapted.plan
        request.programTargets = adapted.targets
        request.equipmentLocationID = location.id
        request.equipmentChanges = adapted.changes
        request.equipmentCanStart = adapted.canStart
        request.soreSpotChanges = adapted.soreSpotChanges
        request.lowImpactChanges = adapted.lowImpactChanges
        request.durationSource = nil
        request.durationSelection = nil
        request.unavailableDurationMinutes = nil
        request.recordsRoute = !source.indoors && recordsRoute(for: adapted.plan)
        request.waterEveryMinutes = source.indoors ? nil : waterReminderMinutes(for: adapted.plan)
        request.skipPreview = request.skipPreview && adapted.canStart && adapted.changes.isEmpty
            && adapted.soreSpotChanges.isEmpty && adapted.lowImpactChanges.isEmpty
    }
}
