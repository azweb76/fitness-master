import Foundation

/// A workout the watch can start: the next plan session or a quick workout.
struct WatchWorkoutOption: Codable, Hashable, Identifiable, Sendable {
    var id: UUID { plan.id }
    var title: String
    var detail: String
    var plan: WorkoutPlan
    var programSessionID: UUID?
    var kind: SessionKind?
}

/// What the phone tells the watch (sent as the WatchConnectivity application context).
struct WatchContext: Codable, Hashable, Sendable {
    var next: WatchWorkoutOption?
    var quick: [WatchWorkoutOption]
    var units: UnitSystem = .imperial

    static let key = "context"

    /// Builds the context from the phone's data. A re-test isn't offered: it needs the phone's benchmark flow.
    static func make(from data: TrainingData) -> WatchContext {
        let log = TrainingLog(workouts: data.workouts)
        var next: WatchWorkoutOption?
        if let program = data.program, let found = log.nextSession(in: program), found.session.kind != .benchmark {
            next = WatchWorkoutOption(title: found.session.kind.title,
                                      detail: "Week \(found.week) · \(found.session.plan.title)",
                                      plan: found.session.plan,
                                      programSessionID: found.session.id,
                                      kind: found.session.kind)
        }
        let custom = data.customWorkouts.map {
            WatchWorkoutOption(title: $0.plan.title, detail: "Your workout · \($0.plan.totalSets) sets", plan: $0.plan)
        }
        let quick = custom + QuickWorkouts.all(equipment: data.profile.equipment).map {
            WatchWorkoutOption(title: $0.title, detail: "\($0.totalSets) sets", plan: $0)
        }
        return WatchContext(next: next, quick: quick, units: data.profile.units)
    }

    func message() throws -> [String: Any] {
        [Self.key: try JSONFileStore<WatchContext>.encode(self)]
    }

    init(next: WatchWorkoutOption?, quick: [WatchWorkoutOption], units: UnitSystem) {
        self.next = next
        self.quick = quick
        self.units = units
    }

    init?(message: [String: Any]) {
        guard let data = message[Self.key] as? Data,
              let context = try? JSONFileStore<WatchContext>.decode(data) else { return nil }
        self = context
    }
}

/// A workout finished on the watch, sent to the phone (WatchConnectivity user info).
/// The watch already saved it to Apple Health, so the phone only records it.
enum WatchWorkoutTransfer {
    static let key = "workout"

    static func message(for workout: CompletedWorkout) throws -> [String: Any] {
        [key: try JSONFileStore<CompletedWorkout>.encode(workout)]
    }

    static func workout(from message: [String: Any]) -> CompletedWorkout? {
        guard let data = message[key] as? Data else { return nil }
        return try? JSONFileStore<CompletedWorkout>.decode(data)
    }
}
