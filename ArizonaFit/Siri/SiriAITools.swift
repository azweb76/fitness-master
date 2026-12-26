#if compiler(>=6.4.4)
import AppIntents
import Foundation

@available(iOS 27.3, *)
@AppIntent(.tool)
struct TrainingEquipmentTool: AppIntent {
    static let title: LocalizedStringResource = "Look Up Training Equipment"
    static let description = IntentDescription("Reads the selected Arizona Fit equipment location, equipment saved at each location, eligible Zone 2 activities, and workout preferences such as training goal, duration, and movement settings. Call this before proposing or drafting a workout or plan.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let training = AppModel.shared.training
        guard !training.loadFailed, training.data.hasCompletedOnboarding else {
            return .result(value: String(localized: "Arizona Fit has no available training profile. Open Arizona Fit to finish setup."))
        }
        return .result(value: SiriTrainingLocations.draftingContext(training.profile))
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct DraftWorkoutTool: AppIntent {
    static let title: LocalizedStringResource = "Draft a Workout"
    static let description = IntentDescription("Creates one workout draft in Arizona Fit using the equipment location selected in the app. Use for a single session, including steady Zone 2 cardio. Opens the draft for review.")
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Workout request", description: "The workout goal and any preferences such as timing, exercise choices, or intensity.")
    var request: String
    @Parameter(title: "Maximum minutes", description: "The requested duration or time limit, including warm-up, rests, and cool-down.")
    var minutes: Int?
    @Parameter(title: "Zone 2", description: "Set true when the person explicitly requests steady Zone 2 cardio, including in a mixed workout.")
    var zoneTwo: Bool?
    @Parameter(title: "Strength", description: "Set true when the person explicitly requests strength exercises, including in a mixed workout.")
    var strength: Bool?

    static var parameterSummary: some ParameterSummary {
        Summary("Draft a workout for \(\.$request)") {
            \.$minutes
            \.$zoneTwo
            \.$strength
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let training = AppModel.shared.training
        guard !training.loadFailed, training.data.hasCompletedOnboarding else {
            return .result(dialog: "Finish setting up your profile in Arizona Fit to draft a workout.")
        }
        let instructions = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instructions.isEmpty, instructions.count <= 2_000 else {
            return .result(dialog: "Describe the workout in a short request with your goal and available time.")
        }
        guard minutes.map({ (1...240).contains($0) }) ?? true else {
            return .result(dialog: "Choose a workout time from 1 to 240 minutes.")
        }
        let location = training.profile.defaultEquipmentLocation
        IntentRouter.shared.pending = .draftTraining(SiriTrainingDraftRequest(instructions: instructions,
            locationIDs: [location.id], weeks: nil, trainingDaysPerWeek: nil, minutesPerWorkout: minutes,
            profileGeneration: training.generation, mode: .workout, requiresZoneTwo: zoneTwo == true,
            requiresStrength: strength == true))
        return .result(dialog: "Opening Arizona Fit to draft a workout with your equipment at \(location.displayName).")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct DraftTrainingPlanTool: AppIntent {
    static let title: LocalizedStringResource = "Draft a Training Plan"
    static let description = IntentDescription("Drafts a workout schedule in Arizona Fit from the requested goal, training days, time per workout, and equipment saved at each location. Opens a draft for review.")
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Plan request", description: "The complete request, with the goal, day or location assignments, time limits, and preferences the person named. If the goal is unclear, ask whether they want a balanced mix, muscle building, cardio, or strength.")
    var request: String

    @Parameter(title: "Locations", description: "Names of the Arizona Fit equipment locations explicitly requested. Leave empty to use the profile’s default location.")
    var locations: [String]?
    @Parameter(title: "Weeks", description: "Number of weeks when the person requests a fixed-length plan.")
    var weeks: Int?
    @Parameter(title: "Training days per week", description: "The requested number of workout days each week, from 1 to 7. Leave empty if unspecified.")
    var trainingDaysPerWeek: Int?
    @Parameter(title: "Maximum minutes per workout", description: "The requested time limit for each workout, from 1 to 240 whole minutes. Leave empty if unspecified.")
    var minutesPerWorkout: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Draft a training plan for \(\.$request)") {
            \.$locations
            \.$weeks
            \.$trainingDaysPerWeek
            \.$minutesPerWorkout
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let training = AppModel.shared.training
        guard !training.loadFailed, training.data.hasCompletedOnboarding else {
            return .result(dialog: "Finish setting up your profile in Arizona Fit to draft a plan.")
        }
        guard !request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, request.count <= 2_000 else {
            return .result(dialog: "Describe the plan in a short request with your goal, training days, and time per workout.")
        }
        guard weeks.map({ (1...52).contains($0) }) ?? true,
              trainingDaysPerWeek.map({ (1...7).contains($0) }) ?? true,
              minutesPerWorkout.map({ (1...240).contains($0) }) ?? true else {
            return .result(dialog: "Check the number of weeks, training days, and minutes per workout.")
        }
        guard let selected = SiriTrainingLocations.resolve(locations ?? [], profile: training.profile) else {
            return .result(dialog: "I couldn’t match those equipment locations. Check their names in Arizona Fit and try again.")
        }
        IntentRouter.shared.pending = .draftTraining(SiriTrainingDraftRequest(instructions: request,
            locationIDs: Set(selected.map(\.id)), weeks: weeks, trainingDaysPerWeek: trainingDaysPerWeek,
            minutesPerWorkout: minutesPerWorkout, profileGeneration: training.generation))
        return .result(dialog: "Opening Arizona Fit to draft a plan for those locations.")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct TodayBriefingTool: AppIntent {
    static let title: LocalizedStringResource = "Arizona Fit Today Briefing"
    static let description = IntentDescription("Reports today's training recommendation and progress toward the activity goal in Arizona Fit.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        let training = app.training
        guard !training.loadFailed, training.data.hasCompletedOnboarding else {
            return .result(dialog: "Open Arizona Fit to finish setting up your training profile.")
        }
        let now = Date()
        let log = training.log(including: training.allowsOwnerServices ? app.health.externalWorkouts : [])
        let minutes = Int(log.minutes(on: now).rounded(.down))
        let recommendation = CoachCopy.title(app.dailyRecommendation(now: now).primary, lowImpact: training.profile.lowImpact)
        return .result(dialog: "\(recommendation). You’ve logged \(minutes) of your \(app.dailyGoalMinutes) activity minutes today.")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct FastingStatusTool: AppIntent {
    static let title: LocalizedStringResource = "Check Fasting Progress"
    static let description = IntentDescription("Reports time left in the active fast and the number of completed fasts this week in Arizona Fit.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        guard app.training.allowsOwnerServices, app.fasting.state.isEnabled else {
            return .result(dialog: "Fasting progress isn’t available for this profile.")
        }
        let now = Date()
        let fasting = app.fasting.state
        let completed = fasting.completedThisWeek(at: now, calendar: .current)
        if let active = fasting.active {
            if active.goalDate <= now {
                return .result(dialog: "You’ve reached your duration goal. You’ve logged \(completed) of \(fasting.weeklyGoal) fasts this week.")
            }
            let remaining = FastingText.duration(active.goalDate.timeIntervalSince(now), roundingUp: true)
            return .result(dialog: "You have \(remaining) left on this fast. You’ve logged \(completed) of \(fasting.weeklyGoal) fasts this week.")
        }
        return .result(dialog: "There’s no fast running. You’ve logged \(completed) of \(fasting.weeklyGoal) fasts this week.")
    }
}

@available(iOS 27.3, *)
enum SiriWaterUnit: String, AppEnum {
    case milliliters, fluidOunces, liters

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Water volume unit"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .milliliters: "Milliliters", .fluidOunces: "Fluid ounces", .liters: "Liters"
    ]

    var unit: UnitVolume {
        switch self {
        case .milliliters: .milliliters
        case .fluidOunces: .fluidOunces
        case .liters: .liters
        }
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct LogWaterTool: AppIntent {
    static let title: LocalizedStringResource = "Log Water in Arizona Fit"
    static let description = IntentDescription("Logs an explicit amount of plain water to Apple Health for the owner profile. Ask which unit if the amount is ambiguous.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Amount", description: "The positive numeric volume of plain water in the specified unit, such as 16 for 16 fluid ounces.")
    var amount: Double

    @Parameter(title: "Unit", description: "The unit specified for the water amount: milliliters, fluid ounces, or liters. Ask if the unit is unclear.")
    var unit: SiriWaterUnit

    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$amount) \(\.$unit) of water") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        let generation = app.training.generation
        guard app.training.allowsOwnerServices else {
            return .result(dialog: "Water logging is available for the owner profile in Arizona Fit.")
        }
        let milliliters = Measurement(value: amount, unit: unit.unit).converted(to: .milliliters).value
        guard milliliters.isFinite, milliliters > 0 else {
            return .result(dialog: "Give me a positive amount of water to log.")
        }
        let units = app.training.profile.units
        let saved = await app.health.logWater(milliliters: milliliters, requestAccessIfNeeded: false) {
            app.training.allowsOwnerServices && app.training.generation == generation
        }
        guard saved else {
            return .result(dialog: "I couldn’t log water. Open Arizona Fit and check that it can write water to Apple Health.")
        }
        let volume = NutritionText.water(milliliters, units: units)
        return .result(dialog: "Logged \(volume) of water.")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct FindTrainingWorkoutTool: AppIntent {
    static let title: LocalizedStringResource = "Find a Workout in Arizona Fit"
    static let description = IntentDescription("Finds eligible workouts by exercise or workout type, time limit, equipment location, and low-impact preference.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Search", description: "A workout name, exercise, or short workout category such as mobility.")
    var query: String?

    @Parameter(title: "Maximum minutes", description: "The time limit for the entire workout, from 1 to 240 whole minutes. Leave empty for no time limit.")
    var minutes: Int?

    @Parameter(title: "Location", description: "An equipment location saved in Arizona Fit. Omit to use the default.")
    var location: String?

    @Parameter(title: "Low impact", description: "Set to true when the person requests a low-impact workout. Otherwise Arizona Fit uses the profile’s low-impact preference.")
    var lowImpact: Bool?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        guard !app.training.loadFailed, app.training.data.hasCompletedOnboarding else {
            return .result(dialog: "Open Arizona Fit to finish setting up your training profile.")
        }
        if let minutes, !(1...240).contains(minutes) {
            return .result(dialog: "Choose a workout time between one and 240 minutes.")
        }
        var data = app.training.data
        guard let selected = SiriTrainingLocations.resolve(location.map { [$0] } ?? [], profile: data.profile)?.first else {
            return .result(dialog: "I couldn’t match that equipment location in Arizona Fit.")
        }
        data.profile.setDefaultEquipmentLocation(selected.id)
        if lowImpact == true { data.profile.lowImpact = true }
        let catalog = WorkoutCatalog(data: data, classMinutes: 45)
        var filter = WorkoutCatalogFilter()
        filter.duration = minutes
        filter.lowImpact = data.profile.lowImpact
        let matches = catalog.results(query: query ?? "", filter: filter).filter { entry in
            entry.preparedPlan.blocks.allSatisfy { block in
                guard let exercise = ExerciseLibrary.bundled.exercise(id: block.exerciseID) else { return false }
                return AITrainingDraft.allows(exercise, at: selected)
            }
        }.prefix(3)
        guard !matches.isEmpty else {
            return .result(dialog: "I couldn’t find a workout that matches those requirements at \(selected.displayName).")
        }
        let choices = matches.map { "\($0.title), \(Int(ceil($0.requirements.seconds / 60))) minutes" }.formatted(.list(type: .and))
        return .result(dialog: "At \(selected.displayName), I found \(choices).")
    }
}
#endif
