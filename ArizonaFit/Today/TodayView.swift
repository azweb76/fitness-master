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
                    TodayScheduledWorkout(recommendation: recommendation,
                                          scheduled: training.data.scheduledSession(on: now)?.session)
                    TomorrowWorkoutCard(now: now)
                    TodayProgressHeader(log: log, now: now, goal: app.dailyGoalMinutes)
                    activityActions(log: log, now: now)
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

    private func activityActions(log: TrainingLog, now: Date) -> some View {
        let today = log.history.filter { log.calendar.isDate($0.date, inSameDayAs: now) }
        return VStack(spacing: DesignTokens.spaceSM) {
            TodayLogExerciseButton()
            if !today.isEmpty {
                Divider()
                NavigationLink {
                    TodayWorkoutHistory(entries: today, units: training.profile.units)
                } label: {
                    TodayLinkRow(title: "Today's workouts", symbol: "clock", value: today.count.formatted())
                }
            }
        }
        .buttonStyle(.plain)
        .fmCard()
    }
}

private struct TomorrowWorkoutCard: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.calendar) private var calendar
    let now: Date

    var body: some View {
        let day = TrainingDay(now, calendar: calendar).adding(1, calendar: calendar)
        let date = day.date(in: calendar)
        let projection = training.calendarBlockPreview(goalMinutes: app.dailyGoalMinutes, startingOn: date, calendar: calendar)
        let schedule = projection?.activeSchedule ?? training.data.activeSchedule
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                Text("Tomorrow").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if training.data.planHasEnded(on: date, calendar: calendar) {
                Label(statusTitle(.planEnded), systemImage: "calendar")
            } else if let schedule {
                if let entry = schedule.entries.first(where: { $0.day == day }), !schedule.isPaused(day) {
                    let title = entry.kind.suggestedTitle(lowImpact: training.profile.lowImpact)
                    if projection != nil {
                        Label(title, systemImage: entry.kind.symbol)
                        Text("Next block preview").font(.subheadline).foregroundStyle(.secondary)
                    } else if training.log.programStatus(for: entry.id).isComplete {
                        Label(title, systemImage: "checkmark.circle")
                        Text(statusTitle(.complete)).font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        NavigationLink {
                            CalendarSessionView(entryID: entry.id)
                        } label: {
                            TodayLinkRow(title: LocalizedStringKey(title), symbol: entry.kind.symbol)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    let status = schedule.status(onEmptyDay: day)
                    Label(statusTitle(status), systemImage: status == .paused ? "pause.circle" : "moon")
                }
            } else if training.data.program != nil {
                NavigationLink {
                    TrainingCalendarView()
                } label: {
                    TodayLinkRow(title: "Set up your training schedule", symbol: "calendar")
                }
                .buttonStyle(.plain)
            } else {
                Label("Your training schedule will appear once your plan is set up.", systemImage: "calendar")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
