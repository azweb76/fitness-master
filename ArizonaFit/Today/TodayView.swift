import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    var body: some View {
        let log = training.log(including: health.externalWorkouts)
        let now = Date()
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.spaceMD) {
                    let recommendation = app.dailyRecommendation(now: now)
                    TodayScheduledWorkout(recommendation: recommendation)
                    if !hasCalendarLink(recommendation) {
                        NavigationLink {
                            TrainingCalendarView()
                        } label: {
                            TodayLinkRow(title: "Training calendar", symbol: "calendar")
                        }
                        .buttonStyle(.plain)
                        .fmCard()
                    }
                    TodayProgressHeader(log: log, now: now, goal: app.dailyGoalMinutes, weeklyGoal: training.profile.daysPerWeek)
                    TodayQuickActions()
                    otherActions(log: log, now: now)
                    if training.allowsOwnerServices { TodayHydrationCard() }
                }
                .padding(DesignTokens.spaceMD)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .background(DesignTokens.groupedBackground.ignoresSafeArea())
            .navigationTitle("Today")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { PersonSwitcher() } }
            .refreshable {
                guard training.allowsOwnerServices else { return }
                await health.refreshNutrition()
                await health.refresh()
                if training.allowsOwnerServices { await app.insights.load(force: true) }
            }
            .task { if training.allowsOwnerServices { await app.insights.load() } }
        }
    }

    private func hasCalendarLink(_ recommendation: DailyCoach.Recommendation) -> Bool {
        if case .calendar = recommendation.primary { return true }
        return false
    }

    private func otherActions(log: TrainingLog, now: Date) -> some View {
        let today = log.history.filter { log.calendar.isDate($0.date, inSameDayAs: now) }
        return VStack(spacing: DesignTokens.spaceSM) {
            if !today.isEmpty {
                NavigationLink {
                    TodayWorkoutHistory(entries: today, units: training.profile.units)
                } label: {
                    TodayLinkRow(title: "Today's workouts", symbol: "clock", value: today.count.formatted())
                }
            }
            NavigationLink {
                TodayMoreTraining()
            } label: {
                TodayLinkRow(title: "More training", symbol: "list.bullet")
            }
        }
        .buttonStyle(.plain)
        .fmCard()
    }
}

struct TodayLinkRow: View {
    let title: LocalizedStringKey
    let symbol: String
    var value: String?

    var body: some View {
        HStack {
            Label(title, systemImage: symbol).font(.subheadline.weight(.medium))
            Spacer()
            if let value { Text(value).foregroundStyle(.secondary) }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct TodayWorkoutHistory: View {
    let entries: [HistoryEntry]
    let units: UnitSystem

    var body: some View {
        List(entries) { entry in
            NavigationLink {
                switch entry {
                case .app(let workout): WorkoutLogDetailView(workout: workout, units: units)
                case .health(let workout): HealthWorkoutDetailView(workout: workout, units: units)
                }
            } label: {
                HistoryRow(entry: entry, units: units)
            }
        }
        .navigationTitle("Today's workouts")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension SessionKind {
    var symbol: String {
        switch self {
        case .strengthA, .strengthB: return "figure.strengthtraining.traditional"
        case .cardio: return "figure.run"
        case .easy: return "figure.walk"
        case .benchmark: return "flag.checkered"
        case .hiit: return "figure.highintensity.intervaltraining"
        case .zoneTwo: return "heart.circle"
        }
    }
}

enum SessionText {
    /// "Goblet squat, Push-up, One-arm row, Plank" (main section only).
    static func outline(_ plan: WorkoutPlan, library: ExerciseLibrary = .bundled) -> String {
        let main = plan.blocks.filter { $0.section == .main }
        let names = main.map { library.exercise(id: $0.exerciseID)?.name ?? $0.exerciseID }
        var unique: [String] = []
        for name in names where !unique.contains(name) { unique.append(name) }
        return unique.joined(separator: ", ")
    }
}
