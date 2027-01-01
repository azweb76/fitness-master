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
                    TodayProgressHeader(log: log, now: now, goal: app.dailyGoalMinutes)
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        if let loss = app.motivation(now: max(context.date, .now)).nextXPLoss,
                           loss.date.timeIntervalSince(context.date) <= XPRules.inactivityDay {
                            XPInactivityWarning(loss: loss)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fmCard()
                        }
                    }
                    upcomingWorkouts(log: log, now: now)
                    activityActions(log: log, now: now)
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

    private func upcomingWorkouts(log: TrainingLog, now: Date) -> some View {
        let calendar = log.calendar
        let recommendation = app.dailyRecommendation(now: now)
        let day = TrainingDay(now, calendar: calendar)
        let week = TodayWeekProgress(log: log, now: now, goal: training.profile.daysPerWeek)
        let unfinished = unfinishedWorkoutYesterday(now: now, calendar: calendar)
        let choices = training.data.usesSavedPlans ? training.data.activeSchedule?.entries.filter {
            $0.day == day && $0.planID != nil && $0.id != recommendation.primary.presentedSessionID
        } ?? [] : []
        return VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text("Upcoming workouts").font(.headline).accessibilityAddTraits(.isHeader)
            Text("\(week.days.formatted()) of \(week.goal.formatted()) workout days this week")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if unfinished != nil, recommendation.primary.presentedSessionID != nil {
                Text("Ready to pick up with today’s workout?")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            TodayScheduledWorkout(recommendation: recommendation,
                                  scheduled: training.data.scheduledSession(on: now, calendar: calendar)?.session)
            if !choices.isEmpty {
                ScheduledWorkoutsSection(title: "Also scheduled today", entries: choices)
            }
            if let unfinished, recommendation.primary == .calendar(.rest) {
                NavigationLink {
                    CalendarSessionView(entryID: unfinished.id)
                } label: {
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        TodayLinkRow(title: "Pick up yesterday’s workout", symbol: "arrow.turn.up.right")
                        Text(unfinished.displayTitle(lowImpact: training.profile.lowImpact))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            Divider()
            TomorrowWorkoutSection(now: now)
        }
        .fmCard()
    }

    private func unfinishedWorkoutYesterday(now: Date, calendar: Calendar) -> ProgramSession? {
        guard let schedule = training.data.activeSchedule,
              schedule.allows(TrainingDay(now, calendar: calendar)),
              let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return nil }
        return training.data.scheduledSessions(on: yesterday, calendar: calendar).map(\.session).first {
            $0.kind != .benchmark && app.canStartPlanSession($0)
        }
    }

    private func activityActions(log: TrainingLog, now: Date) -> some View {
        let today = log.history.filter { log.calendar.isDate($0.date, inSameDayAs: now) }
        return VStack(spacing: DesignTokens.spaceSM) {
            if !today.isEmpty {
                NavigationLink {
                    TodayWorkoutHistory(entries: today, units: training.profile.units)
                } label: {
                    TodayLinkRow(title: "Today's workouts", symbol: "clock", value: today.count.formatted())
                }
                Divider()
            }
            TodayLogButton()
        }
        .buttonStyle(.plain)
        .fmCard()
    }
}

private extension DailyCoach.Action {
    var presentedSessionID: UUID? {
        switch self {
        case .session(let session), .indoors(let session), .shortened(let session, _, _):
            session.scheduled.id
        default: nil
        }
    }
}

private struct ScheduledWorkoutsSection: View {
    let title: LocalizedStringKey
    let entries: [TrainingSchedule.Entry]

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(entries) { entry in ScheduledWorkoutLink(entry: entry) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ScheduledWorkoutLink: View {
    @EnvironmentObject private var training: TrainingStore
    let entry: TrainingSchedule.Entry

    var body: some View {
        let title = entry.displayTitle(lowImpact: training.profile.lowImpact)
        let plan = training.data.planTitle(for: entry.planID)
        if training.log.programStatus(for: entry.id).isComplete {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Label(title, systemImage: "checkmark.circle")
                Text(plan.map { String(localized: "\($0) · Complete") } ?? statusTitle(.complete))
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else if let planID = entry.planID,
                  let plan = training.data.customTrainingPlans.first(where: { $0.id == planID }),
                  !training.data.isPlanRunning(plan) {
            Label(title, systemImage: "stop.circle").foregroundStyle(.secondary)
        } else {
            NavigationLink {
                CalendarSessionView(entryID: entry.id)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    TodayLinkRow(title: LocalizedStringKey(title), symbol: entry.kind.symbol)
                    if let plan { Text(plan).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .buttonStyle(.plain)
        }
    }
}

private struct TomorrowWorkoutSection: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.calendar) private var calendar
    let now: Date

    var body: some View {
        let day = TrainingDay(now, calendar: calendar).adding(1, calendar: calendar)
        let date = day.date(in: calendar)
        let schedule = training.data.activeSchedule
        let entries = schedule?.entries.filter { $0.day == day } ?? []
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                Text("Tomorrow").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if !entries.isEmpty, schedule?.isPaused(day) == false {
                ForEach(entries) { entry in ScheduledWorkoutLink(entry: entry) }
            } else if schedule?.isPaused(day) == true {
                Label(statusTitle(.paused), systemImage: "pause.circle")
            } else if training.data.customTrainingPlans.contains(where: { training.data.isPlanRunning($0, on: date, calendar: calendar) }) {
                Label(statusTitle(.rest), systemImage: "moon")
            } else {
                Label("No workouts scheduled", systemImage: "calendar").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
    @EnvironmentObject private var training: TrainingStore
    @State private var pendingDeletion: ListDeletion<UUID>?
    let entries: [HistoryEntry]
    let units: UnitSystem

    var body: some View {
        let savedIDs = Set(training.data.workouts.map(\.id))
        let visibleEntries = entries.filter { entry in
            if case .app(let workout) = entry { return savedIDs.contains(workout.id) }
            return true
        }
        List {
            ForEach(visibleEntries) { entry in
                NavigationLink {
                    switch entry {
                    case .app(let workout): WorkoutLogDetailView(workout: workout, units: units)
                    case .health(let workout): HealthWorkoutDetailView(workout: workout, units: units)
                    }
                } label: {
                    HistoryRow(entry: entry, units: units)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if case .app(let workout) = entry {
                        Button("Delete", role: .destructive) {
                            pendingDeletion = .init(item: workout.id, name: workout.title, generation: training.generation)
                        }
                    }
                }
            }
            if visibleEntries.isEmpty {
                ContentUnavailableView("No workouts today", systemImage: "clock")
            }
        }
        .confirmListDeletion($pendingDeletion, training: training,
                             message: "This workout and its Arizona Fit details will be removed from your training history.") { id in
            let generation = training.generation
            Task {
                guard generation == training.generation else { return }
                await training.deleteWorkoutInBackground(id: id)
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
