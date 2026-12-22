import AppIntents
import Combine

/// Delivers workout requests from Siri and notification taps to RootView.
@MainActor
final class IntentRouter: ObservableObject {
    static let shared = IntentRouter()

    enum Request: Equatable, Sendable {
        case startTodaysWorkout
        case openTrainingReminder(sessionID: UUID?)
        case showToday
    }

    @Published var pending: Request?
}

/// "Start today's workout in Arizona Fit" opens today's coaching recommendation.
struct StartWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Today's Workout"
    static let description = IntentDescription("Opens Arizona Fit and previews today's recommended workout.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.shared.pending = .startTodaysWorkout
        return .result()
    }
}
