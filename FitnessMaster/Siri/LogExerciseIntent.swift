import AppIntents

/// "Log 20 push-ups in Fitness Master", "Log a plank in Fitness Master" → asks for what's missing, then saves.
struct LogExerciseIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Exercise"
    static let description = IntentDescription("Log reps or a timed hold to Fitness Master. It counts toward your daily goal and streak.")
    static let openAppWhenRun = false

    @Parameter(title: "Exercise")
    var exercise: ExerciseEntity

    @Parameter(title: "Reps")
    var reps: Int?

    @Parameter(title: "Seconds")
    var seconds: Int?

    @Parameter(title: "Weight")
    var weight: Double?

    @Parameter(title: "Sets", default: 1)
    var sets: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$exercise)") {
            \.$reps
            \.$seconds
            \.$weight
            \.$sets
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let library = ExerciseLibrary.bundled.exercise(id: exercise.id) else {
            throw $exercise.needsValueError("Which exercise?")
        }
        var reps = self.reps
        var seconds = self.seconds
        if library.metric == .reps, reps == nil {
            reps = try await $reps.requestValue("How many \(library.name.lowercased())s?")
        }
        if library.metric == .duration, seconds == nil {
            seconds = try await $seconds.requestValue("For how many seconds?")
        }
        let store = TrainingStore.shared
        let workout = QuickLog.workout(exercise: library, sets: min(max(sets, 1), 20), reps: reps.map { min(max($0, 1), 1000) },
                                       seconds: seconds.map { min(max($0, 1), 7200) },
                                       weight: weight, endingAt: Date())
        store.record(workout)
        let count = store.log.workoutCount(on: Date())
        let suffix = count > 1 ? " That's \(count) workouts today." : ""
        return .result(dialog: "Logged \(workout.title).\(suffix)")
    }
}

struct FitnessMasterShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogExerciseIntent(),
            phrases: [
                "Log \(\.$exercise) in \(.applicationName)",
                "Record \(\.$exercise) in \(.applicationName)",
                "Log an exercise in \(.applicationName)",
                "Log a workout with \(.applicationName)",
            ],
            shortTitle: "Log Exercise",
            systemImageName: "figure.strengthtraining.functional")
        AppShortcut(
            intent: StartWorkoutIntent(),
            phrases: [
                "Start today's workout in \(.applicationName)",
                "Start my workout in \(.applicationName)",
                "Start a workout with \(.applicationName)",
                "Train with \(.applicationName)",
            ],
            shortTitle: "Start Today's Workout",
            systemImageName: "figure.run")
    }
}
