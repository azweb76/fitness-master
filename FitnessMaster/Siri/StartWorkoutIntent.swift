import AppIntents
import Combine

/// Hands a Siri request over to the running app. The intent runs in the app's process
/// (openAppWhenRun), sets a request here, and RootView acts on it.
@MainActor
final class IntentRouter: ObservableObject {
    static let shared = IntentRouter()

    enum Request: Equatable { case startTodaysWorkout }

    @Published var pending: Request?
}

/// "Start today's workout in Fitness Master" → opens the app on the next session of the plan.
struct StartWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Today's Workout"
    static let description = IntentDescription("Opens Fitness Master and starts the next session of your plan.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.shared.pending = .startTodaysWorkout
        return .result()
    }
}
