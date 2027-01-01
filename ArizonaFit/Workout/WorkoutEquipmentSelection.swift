import Foundation

struct WorkoutEquipmentSource: Codable, Hashable {
    let plan: WorkoutPlan
    let targets: ProgramWorkoutTargets?
    let indoors: Bool
}

extension AppModel {
    func displayProgramPlan(_ plan: WorkoutPlan, session: ProgramSession) -> WorkoutPlan {
        guard session.customAssignmentID == nil, session.kind == .cardio, training.profile.lowImpact else { return plan }
        var adjusted = plan
        adjusted.title = session.kind.suggestedTitle(lowImpact: true)
        return adjusted
    }

    func previewPrescription(for plan: WorkoutPlan, indoors: Bool = false,
                             equipmentLocationID: String? = nil) -> EquipmentPrescription {
        var prescription = EquipmentPrescription(plan: plan, targets: nil, profile: training.profile,
                                                 equipment: training.profile.workoutEquipmentLocation(equipmentLocationID)?.equipment ?? [], indoors: indoors,
                                                 familiar: familiarExercises)
        prescription.plan = prescription.plan.applyingExerciseDefaults(training.profile)
        return prescription
    }

    func benchmarkPreparation(for original: WorkoutPlan) -> EquipmentPrescription {
        var warmUp = original
        warmUp.blocks = original.blocks.filter { $0.section == .warmUp }
        var prepared = previewPrescription(for: warmUp)
        let compatibleWarmUp = prepared.plan.blocks
        prepared.plan = original
        prepared.plan.blocks = compatibleWarmUp + original.blocks.filter { $0.section != .warmUp }
        prepared.plan = FitnessBenchmark.configureCardio(in: prepared.plan, walkOnly: training.profile.lowImpact)
        return prepared
    }

    func presentEquipmentWorkout(_ original: ActiveWorkoutRequest, indoors: Bool = false, minutes: Int? = nil) {
        var request = original
        request.equipmentSource = WorkoutEquipmentSource(plan: request.plan, targets: request.programTargets, indoors: indoors)
        if let location = training.profile.workoutEquipmentLocation(request.equipmentLocationID) {
            applyEquipment(location, to: &request)
        } else {
            request.equipmentCanStart = false
            request.skipPreview = false
        }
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

    func selectOriginalMovements(_ useOriginal: Bool, requestID: UUID) -> ActiveWorkoutRequest? {
        guard var request = activeWorkout, request.id == requestID,
              let id = request.equipmentLocationID, let location = training.profile.equipmentLocation(id) else { return nil }
        let minutes = request.unavailableDurationMinutes ?? request.durationSelection?.selectedMinutes
        request.useOriginalMovements = useOriginal
        applyEquipment(location, to: &request)
        if let minutes, !request.applyDuration(minutes) { request.unavailableDurationMinutes = minutes }
        activeWorkout = request
        return request
    }

    private var familiarExercises: Set<String> {
        Set(training.data.workouts.flatMap { $0.log.filter { !$0.skipped }.map(\.exerciseID) })
    }

    private func applyEquipment(_ location: EquipmentLocation, to request: inout ActiveWorkoutRequest) {
        guard let source = request.equipmentSource else { return }
        var profile = training.profile
        if request.useOriginalMovements == true {
            profile.lowImpact = false
            profile.lowSpinalLoad = false
        }
        let adapted = EquipmentPrescription(plan: source.plan, targets: source.targets, profile: profile,
                                            equipment: location.equipment, indoors: source.indoors, familiar: familiarExercises)
        request.plan = request.kind == .benchmark || request.prefersSavedInputs == true
            ? adapted.plan : adapted.plan.applyingExerciseDefaults(profile)
        request.programTargets = adapted.targets
        request.equipmentLocationID = location.id
        request.equipmentChanges = adapted.changes
        request.equipmentCanStart = adapted.canStart
        request.soreSpotChanges = adapted.soreSpotChanges
        request.lowImpactChanges = adapted.lowImpactChanges
        request.spinalLoadChanges = adapted.spinalLoadChanges
        request.durationSource = nil
        request.durationSelection = nil
        request.unavailableDurationMinutes = nil
        request.waterEveryMinutes = source.indoors ? nil : waterReminderMinutes(for: adapted.plan)
        request.skipPreview = request.skipPreview && adapted.canStart && adapted.plan.totalSets > 0 && adapted.changes.isEmpty
            && adapted.soreSpotChanges.isEmpty && adapted.lowImpactChanges.isEmpty && adapted.spinalLoadChanges.isEmpty
            // Weights have to be picked and loaded first, so those workouts always open on the ready screen.
            && !adapted.plan.usesWeights()
    }
}
