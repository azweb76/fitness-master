import SwiftUI

struct MilestonesView: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @State private var editor: MilestoneEditor.Request?
    @State private var history: [ExternalWorkout]?
    @State private var historyGeneration: UUID?
    @State private var historyFailed = false
    @State private var pendingDeletion: ListDeletion<UUID>?

    private var external: [ExternalWorkout] {
        guard training.allowsOwnerServices else { return [] }
        guard historyGeneration == training.generation, let history else { return health.externalWorkouts }
        let records = Dictionary((health.externalWorkouts + history).map { ($0.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        return Array(records.values)
    }

    var body: some View {
        let milestones = training.data.milestones.values.sorted {
            if $0.targetSetAt != $1.targetSetAt { return $0.targetSetAt < $1.targetSetAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        let archivedAwards = training.data.milestoneAwards
            .filter { training.data.milestones[$0.key] == nil }
            .sorted { $0.value.earnedAt > $1.value.earnedAt }
        let activity = MilestoneActivity(log: training.log(including: external), benchmarks: training.data.benchmarks,
                                         legacyUnits: training.profile.units, now: Date())
        List {
            if milestones.isEmpty {
                ContentUnavailableView("No personal milestones", systemImage: "flag",
                                       description: Text("Add a target to track it against your training."))
            }
            ForEach(milestones) { milestone in
                let award = training.data.milestoneAwards[milestone.id]
                Section {
                    if milestone.target.metric == .event {
                        if award == nil {
                            Button("Mark event complete") { training.completeMilestoneEvent(id: milestone.id) }
                        }
                    } else {
                        ExerciseLink(exerciseID: milestone.target.exerciseID ?? "") {
                            progressRow(milestone.target, progress: activity.progress(for: milestone.target))
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            deleteAction(for: milestone)
                        }
                    }
                    if let award { awardRow(award) }
                    Button("Edit milestone") { openEditor(for: milestone) }
                        .accessibilityLabel("Edit \(milestone.title)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            deleteAction(for: milestone)
                        }
                } header: {
                    Text(milestone.title)
                }
            }
            if !archivedAwards.isEmpty {
                Section("Past awards") {
                    ForEach(archivedAwards, id: \.key) { entry in
                        ExerciseLink(exerciseID: entry.value.target.exerciseID ?? "") {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(entry.value.title)
                                awardRow(entry.value)
                            }
                        }
                    }
                }
            }
            if historyFailed && training.allowsOwnerServices {
                Text("Full Apple Health history couldn’t load. Recent Health workouts are included.")
                    .foregroundStyle(.secondary)
            }
            if let error = training.saveError { Text(error).foregroundStyle(.secondary) }
        }
        .confirmListDeletion($pendingDeletion, training: training,
                             message: "Any award you already earned stays in Past awards.") { id in
            training.deleteMilestone(id: id)
        }
        .navigationTitle("Personal Milestones")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add milestone", systemImage: "plus") { openEditor() }
                    .disabled(training.loadFailed)
            }
        }
        .sheet(item: $editor) { request in
            MilestoneEditor(request: request, external: external)
        }
        .task(id: training.generation) {
            editor = nil
            await loadHistory()
        }
        .refreshable { await loadHistory() }
    }

    private func deleteAction(for milestone: PersonalMilestone) -> some View {
        Button("Delete", role: .destructive) {
            pendingDeletion = .init(item: milestone.id, name: milestone.title, generation: training.generation)
        }
    }

    private func openEditor(for milestone: PersonalMilestone? = nil) {
        editor = MilestoneEditor.Request(id: milestone?.id ?? UUID(), milestone: milestone,
                                         generation: training.generation, units: training.profile.units)
    }

    private func loadHistory() async {
        let generation = training.generation
        guard training.allowsOwnerServices else { return }
        do {
            let workouts = try await health.allExternalWorkouts()
            guard !Task.isCancelled, training.canSync(generation) else { return }
            history = workouts
            historyGeneration = generation
            historyFailed = false
            training.refreshMilestoneAwards(external: external)
        } catch {
            guard !Task.isCancelled, training.canSync(generation) else { return }
            historyFailed = true
        }
    }

    private func progressRow(_ target: MilestoneTarget, progress: MilestoneProgress) -> some View {
        let units = training.profile.units
        let current = target.metric.formatted(progress.value, units: units)
        let goal = target.metric.formatted(target.amount, units: units)
        return VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            LabeledContent {
                Text("\(current) / \(goal)")
            } label: {
                Text(target.metric.title)
            }
            if let id = target.exerciseID, let exercise = ExerciseLibrary.bundled.exercise(id: id) {
                Text(exercise.name).foregroundStyle(.secondary)
            }
            ProgressView(value: min(progress.value / target.amount, 1))
                .accessibilityLabel("Milestone progress")
                .accessibilityValue("\(current) of \(goal)")
        }
    }

    private func awardRow(_ award: MilestoneAward) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            Label("Earned \(award.earnedAt.formatted(date: .abbreviated, time: .omitted))", systemImage: "trophy")
            if award.target.metric != .event {
                let goal = award.target.metric.formatted(award.target.amount, units: training.profile.units)
                Text("\(award.target.metric.title) · \(goal)").foregroundStyle(.secondary)
                if let id = award.target.exerciseID, let exercise = ExerciseLibrary.bundled.exercise(id: id) {
                    Text(exercise.name).foregroundStyle(.secondary)
                }
            }
        }
        .font(.subheadline)
    }
}

private struct MilestoneEditor: View {
    struct Request: Identifiable {
        let id: UUID
        let milestone: PersonalMilestone?
        let generation: UUID
        let units: UnitSystem
    }

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    let request: Request
    let external: [ExternalWorkout]
    @State private var name: String
    @State private var metric: MilestoneMetric
    @State private var exerciseID: String
    @State private var amount: Double?
    @State private var confirmsDelete = false

    init(request: Request, external: [ExternalWorkout]) {
        self.request = request
        self.external = external
        let milestone = request.milestone
        _name = State(initialValue: milestone?.title ?? "")
        _metric = State(initialValue: milestone?.target.metric ?? .pushUps)
        _exerciseID = State(initialValue: milestone?.target.exerciseID ?? "")
        _amount = State(initialValue: milestone.map { $0.target.metric.displayValue($0.target.amount, units: request.units) })
    }

    private var target: MilestoneTarget {
        let entered = metric == .event ? 1 : amount ?? 0
        let stored = metric.storedTarget(entered, units: request.units)
        let exercise = metric.needsExercise ? exerciseID : nil
        // Keep the original value when opening and resaving a unit-converted target.
        if let previous = request.milestone?.target, previous.metric == metric, previous.exerciseID == exercise,
           amount == metric.displayValue(previous.amount, units: request.units) {
            return previous
        }
        return MilestoneTarget(metric: metric, amount: stored, exerciseID: exercise)
    }

    private var step: Double {
        switch metric {
        case .hold: 5
        case .weight: request.units.weightIncrement
        case .distance: 0.5
        case .pushUps, .workouts, .event, .consistency: 1
        }
    }

    /// What the first tap on + or − gives.
    private var start: Double {
        switch metric {
        case .hold: 60
        case .weight: request.units.fallbackWeight
        case .distance: 3
        case .pushUps: 20
        case .workouts: 10
        case .event, .consistency: 4
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Milestone name", text: $name)
                    Picker("Metric", selection: $metric) {
                        ForEach(MilestoneMetric.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if metric.needsExercise {
                        Picker("Exercise", selection: $exerciseID) {
                            Text("Choose an exercise").tag("")
                            ForEach(exercises) { Text($0.name).tag($0.id) }
                        }
                    }
                    if metric != .event {
                        NumberField(title: "Target", value: $amount, unit: metric.unit(request.units), step: step,
                                    range: step...100_000, start: start, fractionDigits: metric.requiresInteger ? 0 : 10)
                    }
                } footer: {
                    Text(metric.detail)
                }
                if let error = training.saveError { Text(error).foregroundStyle(.secondary) }
                if request.milestone != nil {
                    Button("Delete milestone", role: .destructive) { confirmsDelete = true }
                        .confirmationDialog("Delete this milestone?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                            Button("Delete milestone", role: .destructive) {
                                guard training.generation == request.generation else { return }
                                training.deleteMilestone(id: request.id)
                                if training.data.milestones[request.id] == nil { dismiss() }
                            }
                        }
                }
            }
            .navigationTitle(request.milestone == nil ? "New Milestone" : "Edit Milestone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard request.generation == training.generation else { return }
                        if training.saveMilestone(id: request.id, title: name, target: target, external: external) { dismiss() }
                    }
                    .disabled(!target.isValid || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: metric) {
                exerciseID = ""
                amount = nil
            }
        }
    }

    private var exercises: [Exercise] {
        ExerciseLibrary.bundled.exercises.filter {
            MilestoneTarget(metric: metric, amount: 1, exerciseID: $0.id).isValid
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

private extension MilestoneMetric {
    var title: String {
        switch self {
        case .pushUps: String(localized: "Push-ups")
        case .hold: String(localized: "Hold time")
        case .weight: String(localized: "Weight lifted")
        case .workouts: String(localized: "Workout count")
        case .distance: String(localized: "Workout distance")
        case .event: String(localized: "Event")
        case .consistency: String(localized: "Training consistency")
        }
    }

    var detail: String {
        switch self {
        case .pushUps: String(localized: "Most push-ups in one logged set or measured benchmark. Previous activity can qualify.")
        case .hold: String(localized: "Longest logged set for the selected exercise. Measured plank benchmarks also count.")
        case .weight: String(localized: "Heaviest weight lifted in a logged set of the selected exercise. Previous activity can qualify.")
        case .workouts: String(localized: "Total workouts in your training history, including available Apple Health workouts.")
        case .distance: String(localized: "Longest distance in a single tracked workout, including available Apple Health workouts.")
        case .event: String(localized: "Mark the milestone complete when you finish the event.")
        case .consistency: String(localized: "Most consecutive calendar weeks with a workout. Each workout counts for the week it started.")
        }
    }

    func unit(_ units: UnitSystem) -> String {
        switch self {
        case .pushUps: String(localized: "reps")
        case .hold: String(localized: "sec")
        case .weight: units.weightUnit
        case .workouts: String(localized: "workouts")
        case .distance: units.distanceUnit
        case .consistency: String(localized: "weeks")
        case .event: ""
        }
    }

    func formatted(_ value: Double, units: UnitSystem) -> String {
        let amount = displayValue(value, units: units).formatted(.number.precision(.fractionLength(0...2)))
        return "\(amount) \(unit(units))"
    }
}
