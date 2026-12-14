import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.spaceMD) {
                    goalCard
                    todaysWorkouts
                    sessionCard
                    if health.hasRequestedAccess, health.stepsToday != nil || health.restingHeartRate != nil {
                        healthCard
                    }
                }
                .padding(DesignTokens.spaceMD)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .background(DesignTokens.groupedBackground.ignoresSafeArea())
            .navigationTitle("Today")
            .refreshable { await health.refresh() }
        }
    }

    // MARK: Goal + streak

    private var goalCard: some View {
        let log = training.log(including: health.externalWorkouts)
        let now = Date()
        let minutes = log.minutes(on: now)
        let goal = app.dailyGoalMinutes
        return HStack(spacing: DesignTokens.spaceLG) {
            GoalRing(progress: minutes / Double(goal))
                .frame(width: 92, height: 92)
                .overlay {
                    VStack(spacing: 0) {
                        Text("\(Int(minutes))").font(.title2.weight(.semibold)).monospacedDigit()
                        Text("of \(goal) min").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Int(minutes)) of \(goal) minutes today")
            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                Label("\(log.streak(now: now))-day streak", systemImage: "flame.fill")
                    .font(.headline)
                    .foregroundStyle(DesignTokens.partial)
                Text("\(log.goalDaysThisMonth(goalMinutes: goal, now: now)) goal days this month")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Any workout counts, including the Workout app. One rest day between keeps it going.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .fmCard()
    }

    // MARK: Today's workouts (FitnessMaster + other apps)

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
                    HistoryRow(entry: entry, units: training.profile.units)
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
                Text("Take the 25-minute benchmark and FitnessMaster builds your four-week plan.")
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
            SessionCard(week: next.week, session: next.session, progress: training.log.progress(in: program)) {
                app.start(next.session)
            }
        } else {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Label("Block complete", systemImage: "checkmark.seal.fill")
                    .font(DesignTokens.TypeStyle.title)
                    .foregroundStyle(DesignTokens.complete)
                Text("Nice work. Build your next four weeks from your latest benchmark.")
                    .foregroundStyle(.secondary)
                Button {
                    training.rebuildProgram(goalMinutes: app.dailyGoalMinutes)
                } label: {
                    Text("Build next block").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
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
    let onStart: () -> Void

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
                Text(session.kind == .benchmark ? "Start re-test" : "Start workout").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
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
