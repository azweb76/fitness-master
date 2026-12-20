import SwiftUI

struct TodayScheduledWorkout: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore

    let recommendation: DailyCoach.Recommendation

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            switch recommendation.primary {
            case .recover:
                heading("Recover your workout", symbol: "arrow.clockwise.circle")
            case .benchmark:
                heading("Fitness benchmark", symbol: "flag.checkered")
                Text("About 25 min · Get a four-week plan based on your results.").foregroundStyle(.secondary)
                HeatCard(heat: app.heat, units: training.profile.units)
                startButton("Take the benchmark")
                if training.canSetBenchmarkEstimate {
                    NavigationLink("Skip benchmark and enter estimates") {
                        BenchmarkEstimateForm(profile: training.profile)
                    }
                }
            case .buildPlan:
                heading("Build your plan", symbol: "calendar")
                Text("Use your latest benchmark to build a four-week plan.").foregroundStyle(.secondary)
                startButton("Build your plan")
            case .nextBlock(let level):
                heading("Block complete", symbol: "checkmark.seal.fill")
                Text("Build your next four-week block using your latest benchmark.").foregroundStyle(.secondary)
                startButton("Start \(String(localized: String.LocalizationValue(level.title)))")
            case .calendar:
                heading(Text(CoachCopy.title(recommendation.primary)), symbol: "calendar")
                NavigationLink("Open training calendar") { TrainingCalendarView() }
            case .session(let session):
                sessionContent(session, indoors: false)
            case .indoors(let session):
                sessionContent(session, indoors: true)
            case .shortened(let session, let indoors, let minutes):
                Text("Week \(session.week.formatted()) of \(session.weeks.formatted())")
                    .font(.subheadline).foregroundStyle(.secondary)
                heading(Text(CoachCopy.title(recommendation.primary)), symbol: indoors ? "house" : "timer")
                if let detail = app.coachWorkoutDetail(.shortened(session, indoors: indoors, minutes: minutes)) {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                if indoors || OutdoorCardio.isOutdoor(session.remaining) {
                    HeatCard(heat: app.heat, units: training.profile.units)
                }
                startButton("Preview shortened workout")
            case .routine(let routine):
                heading(Text(CoachCopy.title(.routine(routine))), symbol: "figure.cooldown")
                if let detail = app.coachWorkoutDetail(.routine(routine)) {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                if let reason = recommendation.reasons.first {
                    Text(CoachCopy.reason(reason)).font(.subheadline).foregroundStyle(.secondary)
                }
                if recommendation.reasons.contains(.outdoorHeat) {
                    HeatCard(heat: app.heat, units: training.profile.units)
                }
                startButton("Start workout")
            case .deferSession, .browse:
                heading("Choose a workout", symbol: "list.bullet")
                if let reason = recommendation.reasons.first {
                    Text(CoachCopy.reason(reason)).font(.subheadline).foregroundStyle(.secondary)
                }
                if recommendation.reasons.contains(.outdoorHeat) {
                    HeatCard(heat: app.heat, units: training.profile.units)
                }
                startButton("Browse workouts")
            }
            coachControls
        }
        .fmCard()
    }

    @ViewBuilder
    private func sessionContent(_ session: DailyCoach.Session, indoors: Bool) -> some View {
        let scheduled = session.scheduled
        Text("Week \(session.week.formatted()) of \(session.weeks.formatted())")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        heading(indoors ? Text("Indoor workout") : Text(LocalizedStringKey(scheduled.kind.title)),
                symbol: indoors ? "house" : scheduled.kind.symbol)
        if scheduled.kind == .benchmark {
            Text("About 25 min · Check your progress before the next block.").foregroundStyle(.secondary)
            if OutdoorCardio.isOutdoor(session.remaining) {
                HeatCard(heat: app.heat, units: training.profile.units)
            }
            startButton("Start re-test")
        } else {
            let eased = EquipmentPrescription(plan: session.remaining, targets: nil, profile: training.profile,
                                               equipment: training.profile.equipment, indoors: indoors)
            let outdoor = !indoors && OutdoorCardio.isOutdoor(eased.plan)
            Text(CoachCopy.durationAndExercises(eased.plan)).font(.subheadline).foregroundStyle(.secondary)
            if indoors || outdoor || !eased.soreSpotChanges.isEmpty || app.workoutReadiness == .low {
                Divider()
                if indoors {
                    HeatCard(heat: app.heat, units: training.profile.units)
                }
                TodayWorkoutConditions(isOutdoor: outdoor, sorenessChanges: eased.soreSpotChanges.count) {
                    app.startIndoors(scheduled)
                }
            }
            startButton(indoors ? "Start indoors" : session.partial ? "Finish remaining exercises" : "Start workout")
            NavigationLink("See exercises") {
                SessionDetailView(plan: eased.plan, isDone: false, isPartial: session.partial) {
                    if indoors { app.startIndoors(scheduled) }
                    else { app.start(scheduled) }
                }
            }
            .font(.subheadline)
            .frame(minHeight: 44)
            if session.partial { MarkProgramCompleteButton(sessionID: scheduled.id) }
        }
    }

    private var coachControls: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            DisclosureGroup("Why this workout?") {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                    ForEach(recommendation.reasons.indices, id: \.self) { index in
                        Text(CoachCopy.reason(recommendation.reasons[index]))
                            .foregroundStyle(.secondary)
                    }
                    if let window = recommendation.coolerWindow {
                        Text("Cooler hours: \(window.start.formatted(date: .omitted, time: .shortened))–\(window.end.formatted(date: .omitted, time: .shortened)).")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, DesignTokens.spaceXS)
            }
            .font(.subheadline)
            if recommendation.reasons.contains(.previousDiscomfort) {
                NavigationLink("Review sore spots") { SoreSpotsView() }
                    .font(.subheadline)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.spaceMD) { coachMenus }
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) { coachMenus }
            }
        }
    }

    @ViewBuilder
    private var coachMenus: some View {
        if recommendation.primary != .browse || !recommendation.alternatives.isEmpty {
            workoutOptionsMenu
        }
        switch recommendation.primary {
        case .session, .indoors, .shortened, .routine, .benchmark, .browse: timeMenu
        default: EmptyView()
        }
    }

    private var workoutOptionsMenu: some View {
        Menu {
            ForEach(recommendation.alternatives.indices, id: \.self) { index in
                let action = recommendation.alternatives[index]
                Button(CoachCopy.alternative(action)) { app.takeCoachAction(action) }
            }
            if recommendation.primary != .browse && !recommendation.alternatives.contains(.browse) {
                Button("Browse workouts", systemImage: "square.grid.2x2") { app.takeCoachAction(.browse) }
            }
        } label: {
            Label("Change workout", systemImage: "arrow.left.arrow.right")
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
        }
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
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44)
            } else {
                Label("Time available", systemImage: "clock")
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44)
            }
        }
    }

    private func heading(_ label: LocalizedStringKey, symbol: String) -> some View {
        heading(Text(label), symbol: symbol)
    }

    private func heading(_ label: Text, symbol: String) -> some View {
        Label { label } icon: { Image(systemName: symbol) }
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private func startButton(_ title: LocalizedStringKey) -> some View {
        Button { app.takeCoachAction(recommendation.primary) } label: {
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
