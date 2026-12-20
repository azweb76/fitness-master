import SwiftUI

struct TodayScheduledWorkout: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore

    let action: TodayPlan.Action

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            switch action {
            case .benchmark:
                heading("Fitness benchmark", symbol: "flag.checkered")
                Text("About 25 min · Get a four-week plan based on your results.")
                    .foregroundStyle(.secondary)
                HeatCard(heat: app.heat, units: training.profile.units)
                startButton("Take the benchmark") { app.startBenchmark() }
            case .buildPlan:
                heading("Build your plan", symbol: "calendar")
                Text("Use your latest benchmark to build a four-week plan.")
                    .foregroundStyle(.secondary)
                startButton("Build your plan") { training.rebuildProgram(goalMinutes: app.dailyGoalMinutes) }
            case .nextBlock(let level):
                heading("Block complete", symbol: "checkmark.seal.fill")
                Text("Build your next four-week block using your latest benchmark.")
                    .foregroundStyle(.secondary)
                startButton("Start \(String(localized: String.LocalizationValue(level.title)))") {
                    training.rebuildProgram(goalMinutes: app.dailyGoalMinutes, advance: true)
                }
            case .session(let session, let week, let weeks, let remaining, let partial):
                sessionContent(session, week: week, weeks: weeks, remaining: remaining, partial: partial)
            }
        }
        .fmCard()
    }

    @ViewBuilder
    private func sessionContent(_ session: ProgramSession, week: Int, weeks: Int, remaining: WorkoutPlan, partial: Bool) -> some View {
        Text("Week \(week.formatted()) of \(weeks.formatted())")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        heading(LocalizedStringKey(session.kind.title), symbol: session.kind.symbol)
        if session.kind == .benchmark {
            Text("About 25 min · Check your progress before the next block.")
                .foregroundStyle(.secondary)
            if OutdoorCardio.isOutdoor(remaining) {
                HeatCard(heat: app.heat, units: training.profile.units)
            }
            startButton("Start re-test") { app.start(session) }
        } else {
            let eased = app.easedForSoreSpots(remaining)
            let conditions = OutdoorCardio.isOutdoor(eased.plan)
            let minutes = max(1, Int((WorkoutEstimate.seconds(for: eased.plan) / 60).rounded()))
            let exerciseCount = Set(eased.plan.blocks.map(\.exerciseID)).count
            Text("About \(minutes.formatted()) min · Exercises: \(exerciseCount.formatted())")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if conditions || !eased.changes.isEmpty || app.workoutReadiness == .low {
                Divider()
                TodayWorkoutConditions(isOutdoor: conditions, sorenessChanges: eased.changes.count) {
                    app.startIndoors(session)
                }
            }
            startButton(partial ? "Finish remaining exercises" : "Start workout") { app.start(session) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.spaceMD) { sessionLinks(session, plan: eased.plan, partial: partial) }
                VStack(alignment: .leading, spacing: DesignTokens.spaceXS) { sessionLinks(session, plan: eased.plan, partial: partial) }
            }
            if partial { MarkProgramCompleteButton(sessionID: session.id) }
        }
    }

    @ViewBuilder
    private func sessionLinks(_ session: ProgramSession, plan: WorkoutPlan, partial: Bool) -> some View {
        NavigationLink("See exercises") {
            SessionDetailView(plan: plan, isDone: false, isPartial: partial) { app.start(session, skipPreview: true) }
        }
        .font(.subheadline)
        .frame(minHeight: 44)
        Button {
            app.selectedTab = .train
        } label: {
            Text("Change workout")
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
        }
        .font(.subheadline)
    }

    private func heading(_ label: LocalizedStringKey, symbol: String) -> some View {
        Label(label, systemImage: symbol)
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private func startButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity).multilineTextAlignment(.center) }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("today.primaryWorkoutAction")
    }
}

struct TodayWorkoutConditions: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore

    let isOutdoor: Bool
    let sorenessChanges: Int
    var onIndoors: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            if isOutdoor {
                HeatCard(heat: app.heat, units: training.profile.units, onIndoors: onIndoors)
            }
            if sorenessChanges > 0 {
                NavigationLink {
                    SoreSpotsView()
                } label: {
                    Label("Sore-spot adjustments", systemImage: "bandage")
                }
                .font(.subheadline)
            }
            if app.workoutReadiness == .low {
                NavigationLink {
                    ReadinessView()
                } label: {
                    Label("Readiness is low today", systemImage: "gauge.with.needle")
                }
                .font(.subheadline)
            }
        }
    }
}
