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
        case draftPlan(SiriPlanRequest)
    }

    @Published var pending: Request?
}

struct SiriPlanRequest: Equatable, Identifiable {
    let id = UUID()
    let instructions: String
    let locationIDs: Set<String>
    let weeks: Int?
    let trainingDaysPerWeek: Int?
    let minutesPerWorkout: Int?
    let profileGeneration: UUID

    var prompt: String {
        var constraints = [instructions]
        if let weeks { constraints.append("Plan duration: exactly \(weeks * 7) calendar days.") }
        if let trainingDaysPerWeek { constraints.append("Include exactly \(trainingDaysPerWeek) training weekdays.") }
        if let minutesPerWorkout { constraints.append("Keep every workout at or under about \(minutesPerWorkout) minutes, including rests.") }
        return constraints.joined(separator: "\n")
    }

    func accepts(_ draft: AITrainingDraft) -> Bool {
        guard let plan = draft.plan else { return false }
        if let weeks, plan.duration.dayCount != weeks * 7 { return false }
        if let trainingDaysPerWeek, plan.weekdays.count != trainingDaysPerWeek { return false }
        if let minutesPerWorkout {
            let limit = Double(minutesPerWorkout) * 60
            guard draft.workouts.allSatisfy({ WorkoutEstimate.seconds(for: $0.plan) <= limit }) else { return false }
        }
        return true
    }
}
