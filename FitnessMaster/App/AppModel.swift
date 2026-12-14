import Foundation
import Combine

enum AppTab: Hashable {
    case today, train, progress, settings
}

/// A workout to run full screen.
struct ActiveWorkoutRequest: Identifiable, Hashable {
    let id = UUID()
    var plan: WorkoutPlan
    var programSessionID: UUID?
    var kind: SessionKind?
}

/// Starts the benchmark flow, optionally as the program's re-test session.
struct BenchmarkRequest: Identifiable, Hashable {
    let id = UUID()
    var programSessionID: UUID?
}

/// Central app composition root. Feature stores live here so tabs share one source of truth.
@MainActor
final class AppModel: ObservableObject {
    let training: TrainingStore
    let health: HealthService

    @Published var selectedTab: AppTab = .today
    @Published var activeWorkout: ActiveWorkoutRequest?
    @Published var benchmark: BenchmarkRequest?
    @Published var dailyGoalMinutes: Int {
        didSet { defaults.set(dailyGoalMinutes, forKey: Keys.dailyGoalMinutes) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard,
         training: TrainingStore? = nil,
         health: HealthService? = nil) {
        self.defaults = defaults
        self.training = training ?? TrainingStore()
        self.health = health ?? HealthService(defaults: defaults)
        let stored = defaults.integer(forKey: Keys.dailyGoalMinutes)
        self.dailyGoalMinutes = stored > 0 ? stored : AppModel.defaultDailyGoalMinutes
    }

    static let defaultDailyGoalMinutes = 30
    static let goalOptions = [15, 20, 30, 45, 60]

    func start(_ session: ProgramSession) {
        if session.kind == .benchmark {
            benchmark = BenchmarkRequest(programSessionID: session.id)
        } else {
            activeWorkout = ActiveWorkoutRequest(plan: session.plan, programSessionID: session.id, kind: session.kind)
        }
    }

    func start(quick plan: WorkoutPlan) {
        activeWorkout = ActiveWorkoutRequest(plan: plan)
    }

    func startBenchmark() {
        benchmark = BenchmarkRequest()
    }

    /// Saves a finished (or ended-early) workout if anything was done, and sends it to Health.
    func finish(_ engine: WorkoutEngine, programSessionID: UUID?, kind: SessionKind?) {
        guard let summary = engine.summary, summary.completedSets > 0 else { return }
        let workout = CompletedWorkout(programSessionID: programSessionID, kind: kind,
                                       title: engine.plan.title, summary: summary, log: engine.log)
        training.record(workout)
        Task { await health.save(workout) }
    }

    private enum Keys {
        static let dailyGoalMinutes = "dailyGoalMinutes"
    }
}
