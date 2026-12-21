import SwiftUI

struct TodayScheduledWorkout: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @State private var detail: Detail?

    let recommendation: DailyCoach.Recommendation
    var scheduled: ProgramSession? = nil

    private enum Detail: Hashable {
        case reasons, estimates, browse
    }

    private var action: DailyCoach.Action { recommendation.primary }

    var body: some View {
        let prepared = prescription
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text("Today’s workout").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            heading(prescription: prepared)
            if let scheduled, !isShowing(scheduled) {
                let title = scheduled.kind.suggestedTitle(lowImpact: training.profile.lowImpact)
                Text("On your calendar today: \(title)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if recommendation.reasons.contains(.outdoorHeat) {
                Text(CoachCopy.reason(.outdoorHeat))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if case .routine = action, recommendation.reasons.contains(.lowReadiness) {
                Text(CoachCopy.reason(.lowReadiness))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if showsTimeMenu { timeMenu }
            primaryAction
            if let session = scheduledSession, session.partial {
                MarkProgramCompleteButton(sessionID: session.scheduled.id)
                    .font(.subheadline)
            }
            if let prepared, !prepared.lowImpactChanges.isEmpty || !prepared.spinalLoadChanges.isEmpty {
                Button("Review exercise substitutions", systemImage: "arrow.left.arrow.right") {
                    app.takeCoachAction(action)
                }
                .font(.subheadline)
            }
            if case .benchmark = action, training.canSetBenchmarkEstimate {
                Button("Enter starting estimates") { detail = .estimates }
                    .font(.subheadline)
            }
            if action != .recover { optionsMenu }
        }
        .fmCard()
        .task(id: hasOutdoorContext) {
            if hasOutdoorContext { await app.heat.refresh() }
        }
        .navigationDestination(item: $detail) { detail in
            switch detail {
            case .reasons: reasons
            case .browse: WorkoutBrowserView()
            case .estimates: BenchmarkEstimateForm(profile: training.profile)
            }
        }
    }

    @ViewBuilder
    private func heading(prescription: EquipmentPrescription?) -> some View {
        Label {
            Text(CoachCopy.title(action, lowImpact: training.profile.lowImpact))
        } icon: {
            Image(systemName: symbol)
        }
        .font(.title2.bold())
        .accessibilityAddTraits(.isHeader)

        switch action {
        case .benchmark:
            Text("About 25 min · Use the results to personalize your plan.")
                .foregroundStyle(.secondary)
        case .session(let session) where session.scheduled.kind == .benchmark:
            Text("About 25 min · Check your progress before the next block.")
                .foregroundStyle(.secondary)
        case .buildPlan:
            Text("Choose your workout focus, commitment, and plan duration.")
                .foregroundStyle(.secondary)
        case .nextBlock:
            Text("Build your next four-week block using your latest benchmark.")
                .foregroundStyle(.secondary)
        case .session, .indoors, .shortened, .routine:
            if let plan = prescription?.plan {
                let minutes = max(1, Int(ceil(WorkoutEstimate.seconds(for: plan) / 60)))
                Text("Estimated workout time: \(minutes.formatted()) min").foregroundStyle(.secondary)
                let outline = SessionText.outline(plan)
                if !outline.isEmpty {
                    Text(outline).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        default: EmptyView()
        }
    }

    private var symbol: String {
        switch action {
        case .recover: "arrow.clockwise.circle"
        case .benchmark: "flag.checkered"
        case .buildPlan, .calendar: "calendar"
        case .nextBlock: "checkmark.seal.fill"
        case .session(let session): session.scheduled.kind.symbol
        case .indoors: "house"
        case .shortened(_, let indoors, _): indoors ? "house" : "timer"
        case .routine: "figure.cooldown"
        case .browse, .deferSession: "list.bullet"
        }
    }

    @ViewBuilder
    private var primaryAction: some View {
        switch action {
        case .recover: EmptyView() // Recovery has its own screen in RootView.
        case .benchmark: startButton("Take the benchmark")
        case .buildPlan, .calendar(.planEnded):
            NavigationLink {
                TrainingGoalView()
            } label: {
                Text(action == .calendar(.planEnded) ? "Set up next plan" : "Plan setup")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        case .calendar:
            NavigationLink {
                TrainingCalendarView()
            } label: {
                Text("Open training calendar").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        case .nextBlock(let level): startButton("Start \(String(localized: String.LocalizationValue(level.title)))")
        case .session(let session):
            startButton(session.scheduled.kind == .benchmark ? "Start re-test" :
                session.partial ? "Finish remaining exercises" : "Start workout")
        case .indoors: startButton("Start indoors")
        case .shortened: startButton("Preview shortened workout")
        case .routine: startButton("Start workout")
        case .browse, .deferSession: startButton("Browse workouts", action: .browse)
        }
    }

    private var optionsMenu: some View {
        Menu {
            if !recommendation.reasons.isEmpty || recommendation.coolerWindow != nil {
                Button("Why this workout?", systemImage: "info.circle") { detail = .reasons }
            }
            ForEach(recommendation.alternatives.indices, id: \.self) { index in
                let alternative = recommendation.alternatives[index]
                Button(CoachCopy.alternative(alternative)) { takeAction(alternative) }
            }
            if action != .browse && !recommendation.alternatives.contains(.browse) {
                Button("Browse workouts", systemImage: "square.grid.2x2") { takeAction(.browse) }
            }
        } label: {
            Label("Workout options", systemImage: "ellipsis.circle")
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("today.workoutOptions")
    }

    private var timeMenu: some View {
        Menu {
            Button("Full workout") { app.updateCoachTimeBudget(nil) }
            ForEach(WorkoutDurationAdapter.minutes, id: \.self) { minutes in
                Button("\(minutes.formatted()) minutes") { app.updateCoachTimeBudget(minutes) }
            }
        } label: {
            if let minutes = app.coachTimeBudget?.value(on: Date()) {
                Label("\(minutes.formatted()) min available", systemImage: "clock")
            } else {
                Label("Time available", systemImage: "clock")
            }
        }
    }

    private func isShowing(_ scheduled: ProgramSession) -> Bool {
        if case .session(let session) = action { return session.scheduled.id == scheduled.id }
        return false
    }

    private var showsTimeMenu: Bool {
        switch action {
        case .session(let session): session.scheduled.kind != .benchmark
        case .indoors, .shortened, .routine, .browse: true
        default: false
        }
    }

    private var prescription: EquipmentPrescription? {
        switch action {
        case .benchmark:
            return app.benchmarkPreparation(for: FitnessBenchmark.plan())
        case .session(let session) where session.scheduled.kind == .benchmark:
            return app.benchmarkPreparation(for: session.remaining)
        case .session(let session):
            return app.previewPrescription(for: app.displayProgramPlan(session.remaining, kind: session.scheduled.kind))
        case .indoors(let session):
            return app.previewPrescription(for: session.remaining, indoors: true)
        case .shortened(let session, let indoors, let minutes):
            var prepared = app.previewPrescription(for: session.remaining, indoors: indoors)
            guard let option = WorkoutDurationAdapter.option(for: prepared.plan, minutes: minutes) else { return nil }
            prepared.plan = option.plan
            return prepared
        case .routine(let routine):
            return app.previewPrescription(for: routine.plan)
        default:
            return nil
        }
    }

    private var scheduledSession: DailyCoach.Session? {
        switch action {
        case .session(let session), .indoors(let session), .shortened(let session, _, _): session
        default: nil
        }
    }

    private var hasOutdoorContext: Bool {
        if recommendation.reasons.contains(.outdoorHeat) || action == .benchmark { return true }
        return scheduledSession.map { OutdoorCardio.isOutdoor($0.remaining) } ?? false
    }

    private var reasons: some View {
        List {
            Section {
                ForEach(recommendation.reasons.indices, id: \.self) { index in
                    Text(CoachCopy.reason(recommendation.reasons[index]))
                }
                if let window = recommendation.coolerWindow {
                    Text("Cooler hours: \(window.start.formatted(date: .omitted, time: .shortened))–\(window.end.formatted(date: .omitted, time: .shortened)).")
                }
            }
            if hasOutdoorContext {
                Section {
                    HeatCard(heat: app.heat, units: training.profile.units, onIndoors: indoorAction)
                }
            }
            if recommendation.reasons.contains(.soreSpotSwaps) || recommendation.reasons.contains(.previousDiscomfort) {
                NavigationLink("Review sore spots") { SoreSpotsView() }
            }
            if recommendation.reasons.contains(.lowReadiness) {
                NavigationLink("Readiness is low today") { ReadinessView() }
            }
        }
        .navigationTitle("Why this workout?")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var indoorAction: (() -> Void)? {
        guard case .session(let session) = action, session.scheduled.kind != .benchmark else { return nil }
        return { app.startIndoors(session.scheduled) }
    }

    private func takeAction(_ action: DailyCoach.Action) {
        if action == .browse { detail = .browse }
        else { app.takeCoachAction(action) }
    }

    private func startButton(_ title: LocalizedStringKey, action override: DailyCoach.Action? = nil) -> some View {
        Button { takeAction(override ?? action) } label: {
            Text(title).frame(maxWidth: .infinity).multilineTextAlignment(.center)
        }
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
