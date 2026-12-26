import Combine
import Foundation

/// Delivers system actions and notification taps to RootView.
@MainActor
final class IntentRouter: ObservableObject {
    static let shared = IntentRouter()

    enum Request: Equatable, Sendable {
        case startTodaysWorkout
        case openTrainingReminder(sessionID: UUID?)
        case showToday
        case draftTraining(SiriTrainingDraftRequest)
    }

    @Published var pending: Request?
}

struct SiriTrainingDraftRequest: Equatable, Identifiable {
    let id = UUID()
    let instructions: String
    let locationIDs: Set<String>
    let weeks: Int?
    let trainingDaysPerWeek: Int?
    let minutesPerWorkout: Int?
    let profileGeneration: UUID
    var mode: AITrainingDraft.Mode = .plan
    var requiresZoneTwo = false
    var requiresStrength = false

    var prompt: String {
        var constraints = [instructions]
        if requiresZoneTwo { constraints.append("Include steady cardio with a Zone 2 heart-rate target.") }
        if requiresStrength { constraints.append("Include strength exercises in the main workout.") }
        if let weeks { constraints.append("Plan duration: exactly \(weeks * 7) calendar days.") }
        if let trainingDaysPerWeek { constraints.append("Include exactly \(trainingDaysPerWeek) training weekdays.") }
        if let minutesPerWorkout { constraints.append("Keep every workout at or under about \(minutesPerWorkout) minutes, including rests.") }
        return constraints.joined(separator: "\n")
    }

    func accepts(_ draft: AITrainingDraft) -> Bool {
        switch mode {
        case .workout:
            guard draft.plan == nil, draft.workouts.count == 1, let workout = draft.workouts.first,
                  let locationID = workout.equipmentLocationID, locationIDs.contains(locationID),
                  acceptsWorkoutGoals(workout) else { return false }
        case .plan:
            guard let plan = draft.plan else { return false }
            if let weeks, plan.duration.dayCount != weeks * 7 { return false }
            if let trainingDaysPerWeek, plan.weekdays.count != trainingDaysPerWeek { return false }
        }
        if let minutesPerWorkout {
            let limit = Double(minutesPerWorkout) * 60
            guard draft.workouts.allSatisfy({ WorkoutEstimate.seconds(for: $0.plan) <= limit }) else { return false }
        }
        return true
    }

    func acceptsWorkoutGoals(_ workout: CustomWorkout, library: ExerciseLibrary = .bundled) -> Bool {
        let main = workout.items.filter { $0.resolvedSection == .main }
        if requiresStrength, !main.contains(where: { library.exercise(id: $0.exerciseID)?.kind == .strength }) {
            return false
        }
        return !requiresZoneTwo || main.contains { item in
            item.targetHeartRateZone == ZoneTwo.zone && library.exercise(id: item.exerciseID)?.kind == .cardio
        }
    }
}
