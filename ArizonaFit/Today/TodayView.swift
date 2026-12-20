import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @ScaledMetric(relativeTo: .title2) private var ringSize: CGFloat = 92
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.spaceMD) {
                    goalCard
                    justFiveCard
                    if training.data.hasCompletedOnboarding { LevelCard(status: app.motivation()) }
                    if training.isPrimaryUser { BodyBatteryCard() }
                    WeeklyReportCard()
                    todaysWorkouts
                    retestCard
                    sessionCard
                    heatCard
                    if training.hasBenchmark { SoreSpotsCard(nextPlan: nextSessionPlan) }
                    challengeCards
                    focusCard
                    deskResetCard
                    if training.isPrimaryUser, health.hasRequestedAccess, health.stepsToday != nil || health.restingHeartRate != nil {
                        healthCard
                    }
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
                await health.refresh()
                if training.allowsOwnerServices { await app.insights.load(force: true) }
            }
            .task { if training.allowsOwnerServices { await app.insights.load() } }
        }
    }

    // MARK: Goal + streak

    private var goalCard: some View {
        let log = training.log(including: health.externalWorkouts)
        let now = Date()
        let minutes = log.minutes(on: now)
        let goal = app.dailyGoalMinutes
        // At accessibility text sizes the ring sits above the text instead of beside it.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DesignTokens.spaceMD))
            : AnyLayout(HStackLayout(spacing: DesignTokens.spaceLG))
        return layout {
            GoalRing(progress: minutes / Double(goal))
                .frame(width: ringSize, height: ringSize)
                .overlay {
                    VStack(spacing: 0) {
                        Text("\(Int(minutes))").font(.title2.weight(.semibold)).monospacedDigit()
                        Text("of \(goal) min").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Int(minutes)) of \(goal) minutes today")
            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                let streak = log.streakStatus(now: now)
                HStack(spacing: DesignTokens.spaceSM) {
                    Label("\(streak.days)-day streak", systemImage: "flame.fill")
                        .font(.headline)
                        .foregroundStyle(DesignTokens.partial)
                    if streak.shields > 0 {
                        Label("\(streak.shields)", systemImage: "shield.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DesignTokens.accent)
                            .accessibilityLabel("\(streak.shields) streak shields")
                    }
                }
                if let saved = streak.shieldDays.last, streak.days > 0,
                   let daysAgo = Calendar.current.dateComponents([.day], from: saved, to: Calendar.current.startOfDay(for: now)).day,
                   daysAgo <= 2 {
                    Label(daysAgo <= 1 ? LocalizedStringKey("A shield saved your streak yesterday.")
                                      : LocalizedStringKey("A shield saved your streak."),
                          systemImage: "shield.lefthalf.filled")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.accent)
                }
                Text("\(log.goalDaysThisMonth(goalMinutes: goal, now: now)) goal days this month")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Any workout counts, including the Workout app. One rest day between keeps it going, and shields cover extra missed days.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .fmCard()
    }

    // MARK: Just 5 minutes

    /// Until today has a workout: a five-minute option for low-energy days.
    @ViewBuilder
    private var justFiveCard: some View {
        let log = training.log(including: health.externalWorkouts)
        let now = Date()
        if training.data.hasCompletedOnboarding, log.workoutCount(on: now) == 0 {
            JustFiveCard(streak: log.streak(now: now)) { app.startJustFive() }
        }
    }

    // MARK: Today's workouts (Arizona Fit + other apps)

    @ViewBuilder
    private var todaysWorkouts: some View {
        let today = training.log(including: health.externalWorkouts).history
            .filter { Calendar.current.isDateInToday($0.date) }
        if !today.isEmpty {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Text("TODAY'S WORKOUTS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(today) { entry in
                    NavigationLink {
                        switch entry {
                        case .app(let workout):
                            WorkoutLogDetailView(workout: workout, units: training.profile.units)
                        case .health(let workout):
                            HealthWorkoutDetailView(workout: workout, units: training.profile.units)
                        }
                    } label: {
                        HStack {
                            HistoryRow(entry: entry, units: training.profile.units)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .fmCard()
        }
    }

    // MARK: Session

    @ViewBuilder
    private var sessionCard: some View {
        if !training.hasBenchmark {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Label("Find your starting point", systemImage: "flag.checkered")
                    .font(DesignTokens.TypeStyle.title)
                Text("Take the 25-minute benchmark and Arizona Fit builds your four-week plan.")
                    .foregroundStyle(.secondary)
                Button {
                    app.startBenchmark()
                } label: {
                    Text("Take the benchmark").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .fmCard()
        } else if let program = training.data.program, let next = training.log.nextSession(in: program) {
            let partial = next.session.kind != .benchmark && training.log.programStatus(for: next.session.id) == .partial
            let presentation = ProgramSession(id: next.session.id, kind: next.session.kind,
                                              plan: training.log.prescription(for: next.session).plan)
            SessionCard(week: next.week, session: presentation, progress: training.log.progress(in: program),
                        isPartial: partial, onStart: { app.start(next.session) },
                        onStartFromDetail: { app.start(next.session, skipPreview: true) })
        } else {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Label("Block complete", systemImage: "checkmark.seal.fill")
                    .font(DesignTokens.TypeStyle.title)
                    .foregroundStyle(DesignTokens.complete)
                Text("Nice work. Your next four weeks move up to \(training.currentLevel.next.title).")
                    .foregroundStyle(.secondary)
                Button {
                    training.rebuildProgram(goalMinutes: app.dailyGoalMinutes, advance: true)
                } label: {
                    Text("Start \(training.currentLevel.next.title)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .fmCard()
        }
    }

    /// The plan's next session (not the re-test), for counting sore-spot swaps.
    private var nextSessionPlan: WorkoutPlan? {
        guard let program = training.data.program, let next = training.log.nextSession(in: program),
              next.session.kind != .benchmark else { return nil }
        return training.log.prescription(for: next.session).plan
    }

    // MARK: Heat check

    /// Before an outdoor walk or run: how hot it feels, cooler hours and an indoor option.
    @ViewBuilder
    private var heatCard: some View {
        if let program = training.data.program, let next = training.log.nextSession(in: program),
           next.session.kind != .benchmark, OutdoorCardio.isOutdoor(training.log.prescription(for: next.session).plan) {
            HeatCard(heat: app.heat, units: training.profile.units) { app.startIndoors(next.session) }
        }
    }

    // MARK: Re-test

    /// Shown when the last benchmark is 4+ weeks old and the program isn't already offering the re-test.
    @ViewBuilder
    private var retestCard: some View {
        let status = RetestSchedule.status(lastBenchmark: training.data.latestBenchmark?.date, now: Date())
        let programOffersRetest: Bool = {
            guard let program = training.data.program else { return false }
            return training.log.nextSession(in: program)?.session.kind == .benchmark
        }()
        if case .due(let daysOver) = status, !programOffersRetest {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Label("Re-test due", systemImage: "flag.checkered")
                    .font(DesignTokens.TypeStyle.title)
                Text(daysOver == 0 ? "It's been four weeks since your last benchmark."
                                   : "Your last benchmark was \(RetestSchedule.intervalDays + daysOver) days ago.")
                    .foregroundStyle(.secondary)
                Button("Take the benchmark") { app.startBenchmark() }
                    .buttonStyle(.bordered)
            }
            .fmCard()
        }
    }

    // MARK: Challenges

    @ViewBuilder
    private var challengeCards: some View {
        ForEach(training.activeChallenges, id: \.challenge.id) { progress in
            ChallengeTodayCard(progress: progress) {
                if let day = progress.nextDay { app.start(progress.challenge, day: day) }
            }
        }
    }

    // MARK: Focus

    @ViewBuilder
    private var focusCard: some View {
        if let focus = app.focusSuggestion() {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Text("EXTRA · FOCUS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Label(focus.area.title, systemImage: "scope")
                    .font(.headline)
                Text("A short session for your weakest area right now. \(SessionText.outline(focus.plan)).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Start · about \(Int((WorkoutEstimate.seconds(for: focus.plan) / 60).rounded())) min") {
                        app.start(quick: focus.plan)
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    NavigationLink("See exercises") {
                        SessionDetailView(plan: focus.plan, isDone: false) { app.start(quick: focus.plan, skipPreview: true) }
                    }
                    .font(.subheadline)
                }
            }
            .fmCard()
        }
    }

    // MARK: Desk reset

    /// On workdays during desk hours (or when desk breaks are on), until today's desk reset is done.
    @ViewBuilder
    private var deskResetCard: some View {
        let now = Date()
        let calendar = Calendar.current
        let settings = training.profile.deskBreaks
        let hour = calendar.component(.hour, from: now)
        let isWorkday = DeskBreakSchedule.workdays.contains(calendar.component(.weekday, from: now))
        let inHours = hour >= settings.startHour && hour < settings.endHour
        let doneToday = training.data.workouts.contains {
            $0.title == QuickWorkouts.deskResetTitle && calendar.isDate($0.date, inSameDayAs: now)
        }
        if isWorkday, inHours, !doneToday {
            let plan = QuickWorkouts.deskReset
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Text("EXTRA · DESK BREAK")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Label("5-minute desk reset", systemImage: "figure.stand")
                    .font(.headline)
                Text("Neck, shoulders, hips and wrists. No floor needed.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Start") { app.start(quick: plan) }
                        .buttonStyle(.bordered)
                    Spacer()
                    NavigationLink("See exercises") {
                        SessionDetailView(plan: plan, isDone: false) { app.start(quick: plan, skipPreview: true) }
                    }
                    .font(.subheadline)
                }
            }
            .fmCard()
        }
    }

    // MARK: Health

    private var healthCard: some View {
        HStack {
            if let steps = health.stepsToday {
                StatTile(symbol: "figure.walk", value: steps.formatted(), label: "steps today")
            }
            if let hr = health.restingHeartRate {
                StatTile(symbol: "heart.fill", value: "\(hr)", label: "resting bpm")
            }
        }
    }
}

struct SessionCard: View {
    let week: Int
    let session: ProgramSession
    let progress: (done: Int, total: Int)
    var isPartial = false
    let onStart: () -> Void
    /// Start from the "See exercises" screen (no second preview).
    var onStartFromDetail: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                Text("WEEK \(week) · NEXT UP")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(progress.done)/\(progress.total) done")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Label(session.kind.title, systemImage: session.kind.symbol)
                .font(DesignTokens.TypeStyle.title)
                .symbolRenderingMode(.hierarchical)
            Text(SessionText.outline(session.plan))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("About \(Int((WorkoutEstimate.seconds(for: session.plan) / 60).rounded())) min")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(action: onStart) {
                Text(isPartial ? "Finish remaining exercises" : session.kind == .benchmark ? "Start re-test" : "Start workout")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if isPartial {
                MarkProgramCompleteButton(sessionID: session.id)
            }
            if session.kind != .benchmark {
                NavigationLink("See exercises") {
                    SessionDetailView(plan: session.plan, isDone: false, isPartial: isPartial,
                                      onStart: onStartFromDetail ?? onStart)
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity)
            }
        }
        .fmCard()
    }
}

struct StatTile: View {
    let symbol: String
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            Image(systemName: symbol)
                .foregroundStyle(DesignTokens.missed)
                .accessibilityHidden(true)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .fmCard()
        .accessibilityElement(children: .combine)
    }
}

/// System-style progress ring (single ring; not a copy of Activity rings).
struct GoalRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 10)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(progress >= 1 ? DesignTokens.complete : DesignTokens.accent,
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut, value: progress)
        }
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
