import Foundation

struct WorkoutDurationSource: Codable, Hashable {
    let plan: WorkoutPlan
    let targets: ProgramWorkoutTargets?
    let waterEveryMinutes: Int?
}

extension ActiveWorkoutRequest {
    /// Alters the preview only. The original prescription remains available for Full workout.
    mutating func applyDuration(_ minutes: Int?) -> Bool {
        let source = durationSource ?? WorkoutDurationSource(plan: plan, targets: programTargets,
                                                             waterEveryMinutes: waterEveryMinutes)
        guard let minutes else {
            plan = source.plan
            programTargets = source.targets
            waterEveryMinutes = source.waterEveryMinutes
            durationSelection = nil
            durationSource = nil
            return true
        }
        guard kind != .benchmark, let option = WorkoutDurationAdapter.option(for: source.plan, minutes: minutes) else { return false }
        durationSource = source
        durationSelection = option.selection
        plan = option.plan
        programTargets = source.targets.map(option.applying)
        let outdoors = OutdoorCardio.isOutdoor(plan)
        waterEveryMinutes = outdoors ? source.waterEveryMinutes : nil
        return true
    }
}

extension AppModel {
    func selectWorkoutDuration(_ minutes: Int?, requestID: UUID) -> ActiveWorkoutRequest? {
        guard var request = activeWorkout, request.id == requestID, request.applyDuration(minutes) else { return nil }
        request.unavailableDurationMinutes = nil
        activeWorkout = request
        return request
    }

    func durationFallback(within minutes: Int) -> DailyCoach.Routine? {
        [.fiveMinutes, .deskReset, .mobility].first { (routine: DailyCoach.Routine) in
            let prescription = previewPrescription(for: routine.plan)
            return prescription.canStart && WorkoutEstimate.seconds(for: prescription.plan) <= Double(minutes) * 60
        }
    }

    func startDurationFallback(_ routine: DailyCoach.Routine, requestID: UUID) {
        guard activeWorkout?.id == requestID else { return }
        presentEquipmentWorkout(ActiveWorkoutRequest(plan: routine.plan, workoutSource: routine.source))
    }
}
