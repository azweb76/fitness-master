import SwiftUI

struct TrainView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @AppStorage("hiitClassMinutes") private var classMinutes = 45
    @AppStorage("zoneTwoMinutes") private var zoneTwoMinutes = 45
    @State private var creatingWorkout = false
    @State private var search = ""
    @State private var filter = WorkoutCatalogFilter()
    @State private var showingFilters = false

    var body: some View {
        let catalog = WorkoutCatalog(data: training.data, classMinutes: classMinutes, zoneTwoMinutes: zoneTwoMinutes)
        NavigationStack {
            List {
                if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filter == WorkoutCatalogFilter() {
                    home(catalog)
                } else {
                    WorkoutSearchResults(entries: catalog.results(query: search, filter: filter))
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Train")
            .searchable(text: $search, prompt: "Workout or exercise")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    WorkoutFilterButton(active: filter != WorkoutCatalogFilter()) { showingFilters = true }
                }
            }
            .sheet(isPresented: $showingFilters) { WorkoutFilterEditor(filter: $filter) }
            .sheet(isPresented: $creatingWorkout) { CustomWorkoutEditor() }
        }
    }

    @ViewBuilder
    private func home(_ catalog: WorkoutCatalog) -> some View {
        let favorites = catalog.entries.filter { training.data.favoriteWorkoutIDs.contains($0.id) }
        let recent = RecentWorkout.list(training.data.workouts)
        TrainingWeekOverview(now: Date())
        Section {
            NavigationLink {
                List { programSections }
                    .navigationTitle("Training plan")
                    .listStyle(.insetGrouped)
            } label: {
                Label("Training plan", systemImage: "list.bullet.rectangle")
            }
            NavigationLink {
                WorkoutBrowserView()
            } label: {
                Label("Browse workouts", systemImage: "square.grid.2x2")
            }
            NavigationLink {
                WorkoutModesView()
            } label: {
                Label("Classes and timers", systemImage: "bolt.heart")
            }
            NavigationLink {
                MoreTrainingView()
            } label: {
                Label("More training", systemImage: "list.bullet")
            }
        }

        Section("Quick workouts") {
            Button("5 minutes", systemImage: "timer") { app.startJustFive() }
            NavigationLink {
                ShortWalkView()
            } label: {
                Label("Short walk", systemImage: "figure.walk")
            }
            Button("Mobility", systemImage: "figure.cooldown") {
                app.start(quick: QuickWorkouts.mobility, source: .builtIn(.mobility))
            }
        }

        if !favorites.isEmpty {
            Section("Favorites") {
                ForEach(favorites.prefix(3)) { WorkoutCatalogLink(entry: $0) }
                if favorites.count > 3 {
                    NavigationLink("All favorites") {
                        List(favorites) { WorkoutCatalogLink(entry: $0) }.navigationTitle("Favorites")
                    }
                }
            }
        }

        if !recent.isEmpty {
            Section("Recently performed") {
                ForEach(recent.prefix(3)) { RecentWorkoutRow(recent: $0) }
                if recent.count > 3 {
                    NavigationLink("All recent workouts") {
                        List(recent) { RecentWorkoutRow(recent: $0) }.navigationTitle("Recently performed")
                    }
                }
            }
        }

        Section("Your workouts") {
            Button("New workout", systemImage: "plus") { creatingWorkout = true }
            ForEach(catalog.entries.filter { $0.category == .custom }) { WorkoutCatalogLink(entry: $0) }
        }

        Section("Library") {
            NavigationLink {
                ChallengesListView()
            } label: {
                Label("Challenges", systemImage: "trophy")
            }
            NavigationLink {
                ExerciseLibraryView(library: .bundled)
            } label: {
                Label("Exercises", systemImage: "list.bullet.rectangle")
            }
        }
    }

    @ViewBuilder
    private var programSections: some View {
        Section {
            NavigationLink {
                TrainingGoalView()
            } label: {
                LabeledContent("Plan setup", value: (training.data.program?.resolvedGoal ?? training.profile.goal).title)
            }
            if let duration = training.profile.planDuration {
                LabeledContent("Plan duration", value: duration.summary(in: .current))
            }
        }
        if let program = training.data.program {
            let log = training.log
            let done = log.completedSessionIDs
            let hasEnded = training.data.planHasEnded(on: Date())
            let scheduledIDs = training.data.activeSchedule.map { Set($0.entries.map(\.id)) }
            let currentWeek = hasEnded ? nil : log.nextSession(in: program)?.week
            ForEach(program.weeks, id: \.number) { week in
                let sessions = week.sessions.filter {
                    training.profile.planDuration == nil || scheduledIDs?.contains($0.id) == true || done.contains($0.id)
                }
                if !sessions.isEmpty {
                    Section {
                        ForEach(sessions) { session in
                            let partial = session.kind != .benchmark && log.programStatus(for: session.id) == .partial
                            if !app.canStartPlanSession(session) {
                                NavigationLink {
                                    ReadOnlyProgramSession(session: session)
                                } label: {
                                    programSessionLabel(session, done: done.contains(session.id), partial: partial)
                                }
                            } else {
                                Button { app.start(session) } label: {
                                    programSessionLabel(session, done: done.contains(session.id), partial: partial)
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    } header: {
                        HStack {
                            Text("\(program.title) · Week \(week.number)")
                            if week.isDeload { Text("· lighter week") }
                            Spacer()
                            if week.number == currentWeek { Text("Current").foregroundStyle(DesignTokens.accent) }
                        }
                    }
                }
            }
        } else {
            Section {
                VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                    Text("No plan yet").font(.headline)
                    Text("Take the benchmark to personalize your training plan.")
                        .foregroundStyle(.secondary)
                    Button("Take the benchmark") { app.startBenchmark() }
                        .buttonStyle(.borderedProminent)
                    if training.canSetBenchmarkEstimate {
                        NavigationLink("Skip benchmark and enter estimates") {
                            BenchmarkEstimateForm(profile: training.profile)
                        }
                    }
                }
                .padding(.vertical, DesignTokens.spaceXS)
            }
        }
    }
    private func programSessionLabel(_ session: ProgramSession, done: Bool, partial: Bool) -> some View {
        HStack {
            Label(session.kind.suggestedTitle(lowImpact: training.profile.lowImpact), systemImage: session.kind.symbol)
                .symbolRenderingMode(.hierarchical)
            Spacer()
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DesignTokens.complete)
                    .accessibilityLabel("Done")
            } else if partial {
                Text("Partial").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

}

struct ReadOnlyProgramSession: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    let session: ProgramSession

    var body: some View {
        let log = training.log
        let plan = app.displayProgramPlan(log.prescription(for: session).plan, kind: session.kind)
        let prepared = session.kind == .benchmark ? app.benchmarkPreparation(for: plan) : app.previewPrescription(for: plan)
        SessionDetailView(plan: prepared.plan, isDone: log.programStatus(for: session.id).isComplete,
                          lowImpactChanges: prepared.lowImpactChanges, spinalLoadChanges: prepared.spinalLoadChanges)
    }
}

/// A read-only exercise list for a proposed or ended plan.
struct SessionDetailView: View {
    let plan: WorkoutPlan
    let isDone: Bool
    var lowImpactChanges: [LowImpact.Change] = []
    var spinalLoadChanges: [EquipmentPrescription.Change] = []

    var library: ExerciseLibrary = .bundled

    var body: some View {
        List {
            Section {
                if let purpose = QuickWorkouts.purpose(of: plan.title) {
                    Text(purpose).foregroundStyle(.secondary)
                }
                if let interval = plan.interval {
                    LabeledContent("Format", value: String(localized: String.LocalizationValue(interval.format.subtitle)))
                }
                LabeledContent("Estimated time", value: "\(Int((WorkoutEstimate.seconds(for: plan) / 60).rounded())) min")
                if plan.interval?.format != .amrap {
                    LabeledContent("Sets", value: "\(plan.totalSets)")
                }
                if isDone {
                    Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(DesignTokens.complete)
                }
            }
            if !lowImpactChanges.isEmpty { LowImpactChangesSection(changes: lowImpactChanges, library: library) }
            if !spinalLoadChanges.isEmpty { SpinalLoadChangesSection(changes: spinalLoadChanges, library: library) }
            ForEach([WorkoutSection.warmUp, .main, .coolDown], id: \.self) { section in
                let blocks = plan.blocks.filter { $0.section == section }
                if !blocks.isEmpty {
                    Section(section.title) {
                        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                            let exercise = library.exercise(id: block.exerciseID)
                            NavigationLink {
                                if let exercise { ExerciseDetailView(exercise: exercise, showsReplacementSettings: true) }
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                        Text(exercise?.name ?? block.exerciseID)
                                        Text(plan.interval != nil
                                             ? PlanText.sets(block, format: plan.interval?.format)
                                             : block.supersetGroup.map { "Superset \($0) · " + PlanText.sets(block) } ?? PlanText.sets(block))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: exercise?.symbol ?? "figure.mixed.cardio")
                                        .symbolRenderingMode(.hierarchical)
                                        .foregroundStyle(DesignTokens.accent)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(plan.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
