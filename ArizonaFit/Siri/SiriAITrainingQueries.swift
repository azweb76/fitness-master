#if compiler(>=6.4.4)
import AppIntents
import Foundation

@available(iOS 27.3, *)
@AppIntent(.tool)
struct TrainingScheduleTool: AppIntent {
    static let title: LocalizedStringResource = "Check Scheduled Training"
    static let description = IntentDescription("Lists the workout sessions scheduled on a specified date in Arizona Fit. Defaults to today.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Training date", description: "The calendar day to check for scheduled workouts. Leave empty to check today.")
    var date: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Check scheduled training") { \.$date }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let training = AppModel.shared.training
        guard !training.loadFailed, training.data.hasCompletedOnboarding else {
            return .result(dialog: "Open Arizona Fit to check your training setup.")
        }
        let day = date ?? Date()
        let names = training.data.scheduledSessions(on: day).map {
            $0.session.displayTitle(lowImpact: training.profile.lowImpact)
        }
        let dateLabel = day.formatted(date: .abbreviated, time: .omitted)
        guard !names.isEmpty else { return .result(dialog: "There are no workouts scheduled for \(dateLabel).") }
        return .result(dialog: "On \(dateLabel), you have \(names.formatted(.list(type: .and))).")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct WeeklyTrainingProgressTool: AppIntent {
    static let title: LocalizedStringResource = "Summarize Weekly Training"
    static let description = IntentDescription("Reports this week’s training minutes and current training streak in Arizona Fit.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        guard !app.training.loadFailed, app.training.data.hasCompletedOnboarding else {
            return .result(dialog: "Open Arizona Fit to check your training setup.")
        }
        let now = Date()
        let log = app.training.log(including: app.training.allowsOwnerServices ? app.health.externalWorkouts : [])
        let minutes = Int((log.weeklyMinutes(weeks: 1, now: now).last?.minutes ?? 0).rounded(.down))
        let streak = log.streak(now: now)
        return .result(dialog: "You’ve logged \(minutes) training minutes this week. Your current streak is \(streak) days.")
    }
}

@available(iOS 27.3, *)
@AppIntent(.tool)
struct ExerciseFormTool: AppIntent {
    static let title: LocalizedStringResource = "Look Up Exercise Form"
    static let description = IntentDescription("Reads the Arizona Fit form guide for an exercise, including the muscles it works and common mistakes.")

    @Parameter(title: "Exercise", description: "The Arizona Fit library exercise to look up, such as Goblet squat.")
    var exercise: ExerciseEntity

    static var parameterSummary: some ParameterSummary { Summary("Look up form for \(\.$exercise)") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let guide = FormGuides.guide(for: exercise.id) else {
            return .result(dialog: "Arizona Fit doesn’t have a form guide for that exercise.")
        }
        let muscles = String(localized: String.LocalizationValue(guide.works))
        let mistakes = guide.mistakes.map { String(localized: String.LocalizationValue($0)) }.formatted(.list(type: .and))
        return .result(dialog: "\(exercise.name) works \(muscles). Common form mistakes include \(mistakes).")
    }
}
#endif
