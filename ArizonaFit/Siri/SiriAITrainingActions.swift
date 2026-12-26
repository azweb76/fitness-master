#if compiler(>=6.4.4)
import AppIntents
import Foundation

@available(iOS 27.3, *)
@AppIntent(.tool)
struct StartTodayTrainingTool: AppIntent {
    static let title: LocalizedStringResource = "Preview Today’s Workout"
    static let description = IntentDescription("Opens Arizona Fit and previews the recommended or scheduled workout for today.")
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.shared.pending = .startTodaysWorkout
        return .result()
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct LogCompletedExerciseTool: AppIntent {
    static let title: LocalizedStringResource = "Log a Completed Exercise"
    static let description = IntentDescription("Logs exercise sets with repetitions or a timed hold in Arizona Fit. Optional weight uses the training profile’s units.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Exercise", description: "The Arizona Fit library exercise the person completed, such as Push-up or Plank.")
    var exercise: ExerciseEntity
    @Parameter(title: "Sets", description: "The number of completed sets, from 1 to 20. Defaults to 1.", default: 1)
    var sets: Int
    @Parameter(title: "Repetitions", description: "Repetitions completed per set, from 1 to 1,000. Use for exercises measured in repetitions.")
    var reps: Int?
    @Parameter(title: "Seconds", description: "Time completed per set in whole seconds, from 1 to 7,200. Use for timed exercises, such as 90 for a 1-minute 30-second plank.")
    var seconds: Int?
    @Parameter(title: "Weight in profile units", description: "The optional nonnegative load per set for a weighted exercise, expressed in the training profile’s pounds or kilograms.")
    var weight: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$exercise)") {
            \.$sets
            \.$reps
            \.$seconds
            \.$weight
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppModel.shared.training
        guard store.data.hasCompletedOnboarding, !store.loadFailed else {
            return .result(dialog: "Open Arizona Fit to finish setting up your training profile.")
        }
        guard let movement = ExerciseLibrary.bundled.exercise(id: exercise.id) else {
            throw $exercise.needsValueError("Which exercise?")
        }
        let generation = store.generation
        var count = reps
        var time = seconds
        if movement.metric == .reps, count == nil {
            count = try await $reps.requestValue("How many repetitions per set?")
        }
        if movement.metric == .duration, time == nil {
            time = try await $seconds.requestValue("How many seconds per set?")
        }
        guard store.generation == generation else {
            return .result(dialog: "The active profile changed. Ask again with the right profile selected.")
        }
        guard (1...20).contains(sets), count.map({ (1...1000).contains($0) }) ?? true,
              time.map({ (1...7200).contains($0) }) ?? true, weight.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            return .result(dialog: "Check the number of sets, repetitions, time, or weight and try again.")
        }
        let workout = QuickLog.workout(exercise: movement, sets: sets, reps: count, seconds: time,
                                       weight: weight, endingAt: Date())
        guard await store.recordInBackground(workout) else {
            return .result(dialog: "I couldn’t save the exercise in Arizona Fit.")
        }
        return .result(dialog: "Logged \(workout.title).")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct StartFastingTool: AppIntent {
    static let title: LocalizedStringResource = "Start a Fast in Arizona Fit"
    static let description = IntentDescription("Starts the shared iPhone and Watch fasting timer using today's planned duration or the default duration.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        guard app.training.allowsOwnerServices, app.fasting.state.isEnabled else {
            return .result(dialog: "Fasting is unavailable. Open Arizona Fit to check your fasting settings.")
        }
        guard app.fasting.state.active == nil else { return .result(dialog: "A fast is already running.") }
        app.fasting.state.start(at: Date())
        guard let active = app.fasting.state.active else { return .result(dialog: "I couldn’t start a fast.") }
        return .result(dialog: "Started your \(FastingText.hours(active.goalHours)) fast.")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct EndFastingTool: AppIntent {
    static let title: LocalizedStringResource = "End and Log a Fast in Arizona Fit"
    static let description = IntentDescription("Asks for confirmation, then ends and logs the active fast in Arizona Fit.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        guard app.training.allowsOwnerServices, let active = app.fasting.state.active else {
            return .result(dialog: "There’s no active fast to end for this profile.")
        }
        let generation = app.training.generation
        try await requestConfirmation(dialog: "End and log the current fast?")
        guard app.training.allowsOwnerServices, app.training.generation == generation,
              app.fasting.state.active == active else {
            return .result(dialog: "The fast or profile changed. Check Arizona Fit and ask again.")
        }
        let now = Date()
        guard now >= active.startedAt else { return .result(dialog: "I couldn’t end this fast. Check the current time in Arizona Fit.") }
        app.fasting.state.end(at: now)
        return .result(dialog: "Ended and logged your fast after \(FastingText.duration(active.elapsed(at: now))).")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct HydrationStatusTool: AppIntent {
    static let title: LocalizedStringResource = "Check Today’s Hydration"
    static let description = IntentDescription("Reports water recorded today, the daily goal, and expected hydration pace in Arizona Fit.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        guard app.training.allowsOwnerServices, app.health.nutritionReads.contains(.water) else {
            return .result(dialog: "Water progress is unavailable. Open Arizona Fit to check your hydration setup.")
        }
        let generation = app.training.generation
        await app.health.refreshNutrition()
        guard app.training.generation == generation, app.training.allowsOwnerServices,
              let snapshot = app.health.nutritionSnapshot, case .loaded = snapshot.read(.water) else {
            return .result(dialog: "I couldn’t read today’s hydration progress.")
        }
        let now = Date()
        guard let total = snapshot.total(.water, day: Calendar.current.startOfDay(for: now)) else {
            return .result(dialog: "No water entries are visible for today.")
        }
        let units = app.training.profile.units
        let amount = NutritionText.water(total, units: units)
        let goal = UserDefaults.standard.integer(forKey: "nutrition.waterGoalML")
        guard goal > 0 else { return .result(dialog: "You’ve logged \(amount) of water today.") }
        let target = NutritionText.water(Double(goal), units: units)
        if let hours = WakingHours(rawValue: UserDefaults.standard.integer(forKey: WakingHours.storageKey)),
           let expected = hours.expectedProgressToday(at: now, calendar: .current) {
            let pace = expected.formatted(.percent.precision(.fractionLength(0)))
            return .result(dialog: "You’ve logged \(amount) of your \(target) water goal. Your expected pace is \(pace) by now.")
        }
        return .result(dialog: "You’ve logged \(amount) of your \(target) water goal today.")
    }
}
#endif
