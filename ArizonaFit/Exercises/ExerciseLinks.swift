import SwiftUI

/// A row that opens an exercise to edit it, with its form notes and demonstration.
/// Falls back to plain content for an unknown id.
struct ExerciseLink<Content: View>: View {
    let exerciseID: String
    @ViewBuilder let content: () -> Content
    @Environment(\.exerciseLocationID) private var locationID

    var body: some View {
        if let exercise = ExerciseLibrary.bundled.exercise(id: exerciseID) {
            NavigationLink {
                EditableExerciseView(exercise: exercise)
                    .environment(\.exerciseLocationID, locationID)
            } label: {
                content()
            }
        } else {
            content()
        }
    }
}

/// Text that opens an exercise to edit it in a sheet, for places outside a list.
struct ExerciseSheetButton<Content: View>: View {
    let exerciseID: String
    @ViewBuilder let content: () -> Content
    @State private var opened: Exercise?

    var body: some View {
        if let exercise = ExerciseLibrary.bundled.exercise(id: exerciseID) {
            Button { opened = exercise } label: { content().contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Edit exercise")
                .sheet(item: $opened) { ExerciseDetailSheet(exercise: $0) }
        } else {
            content()
        }
    }
}

/// The ⓘ button that shows an exercise's details in a sheet, for places where the row itself
/// does something else (the workout screen, the custom workout editor, the exercise picker).
struct ExerciseInfoButton: View {
    let exercise: Exercise?
    @State private var showing = false

    var body: some View {
        if let exercise {
            Button {
                showing = true
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("About \(exercise.name)")
            .sheet(isPresented: $showing) {
                ExerciseDetailSheet(exercise: exercise)
            }
        }
    }
}

/// An exercise opened to edit in a sheet with a Done button. The workout behind it keeps running.
struct ExerciseDetailSheet: View {
    let exercise: Exercise
    var workoutStatus: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            EditableExerciseView(exercise: exercise, showsWeightFinder: workoutStatus == nil)
                .safeAreaInset(edge: .top) {
                    if let workoutStatus {
                        Label(workoutStatus, systemImage: "timer")
                            .font(.subheadline)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DesignTokens.spaceXS)
                            .background(.regularMaterial)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// A finished workout: what was done, set by set, grouped by exercise. Each exercise opens its details.
struct WorkoutLogDetailView: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @State private var reviewingWeight = false
    @State private var editingSet: LoggedSetEditor.Selection?
    @State private var healthSamples: [HeartRateSample]?
    @State private var companionDistance: Double?
    let workout: CompletedWorkout
    let units: UnitSystem

    private var currentWorkout: CompletedWorkout {
        training.data.workouts.first { $0.id == workout.id } ?? workout
    }

    private var exerciseOrder: [String] {
        var seen = Set<String>()
        return currentWorkout.log.map(\.exerciseID).filter { seen.insert($0).inserted }
    }

    var body: some View {
        let cardioStats = CardioExerciseHistory.summarize(workout: currentWorkout, healthSamples: healthSamples ?? [],
                                                         maxHeartRate: training.allowsOwnerServices ? health.maxHeartRate : nil,
                                                         companionDistance: companionDistance)
        let hasNonCardio = cardioStats.isEmpty || currentWorkout.log.contains { !$0.skipped && cardioStats[$0.exerciseID] == nil }
        List {
            Section {
                LabeledContent("Date", value: workout.date.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Time", value: "\(Int(workout.minutes.rounded())) min")
                LabeledContent("Sets", value: "\(workout.summary.completedSets)")
                if let record = workout.durationRecord {
                    LabeledContent("Selected time", value: "\(record.selection.selectedMinutes.formatted()) min")
                    LabeledContent("Original estimate", value: "\(Int(ceil(Double(record.selection.originalSeconds) / 60)).formatted()) min")
                    if record.selection.reason.isShortened {
                        Label(record.completion == .completed ? "Shortened workout completed" : "Shortened workout partially completed",
                              systemImage: record.completion == .completed ? "checkmark.circle" : "circle.lefthalf.filled")
                            .font(.subheadline)
                    }
                }
                if workout.programCredit?.attemptWasPartial == true {
                    Label("Partial program workout", systemImage: "circle.lefthalf.filled")
                }
            }
            if currentWorkout.canReviewWeightUnits {
                Section {
                    if let reviewed = currentWorkout.loggedWeightUnits, currentWorkout.weightUnitsReviewedAt != nil {
                        LabeledContent("Original units", value: reviewed.weightUnit)
                    }
                    Button("Review weight units") { reviewingWeight = true }
                }
            }
            if let changes = currentWorkout.targetChanges, !changes.isEmpty {
                Section {
                    WorkoutTargetReviewButton(changes: changes, units: currentWorkout.replay?.units ?? units,
                                              sourceWorkoutID: currentWorkout.targetSourceWorkoutID)
                }
            }
            if workout.kind != .benchmark { SavedWorkoutFeedbackSection(workoutID: workout.id) }
            if let summary = currentWorkout.indoorBikeSummary,
               !hasExerciseSummary(for: .bike, in: cardioStats) {
                Section("Air bike") { FitnessMachineSummaryRows(summary: summary, units: units) }
            }
            ForEach(RogueEchoMachine.allCases) { machine in
                if let summary = currentWorkout.rogueMachineSummaries?[machine],
                   !hasExerciseSummary(for: machine, in: cardioStats) {
                    Section(LocalizedStringKey(machine.equipment.displayName)) {
                        FitnessMachineSummaryRows(summary: summary, units: units)
                    }
                }
            }
            if let route = workout.route, !route.isEmpty {
                WorkoutRouteSection(workout: workout, route: route, units: units)
            }
            if hasNonCardio {
                WorkoutHeartRateSection(start: workout.summary.startedAt, end: workout.summary.endedAt, saved: workout.heartRate,
                                        echoTrace: currentWorkout.echoTrace, healthSamples: healthSamples)
                if let zones = workout.heartRateSummary { WorkoutZonesSection(summary: zones) }
            } else if let recovery = workout.heartRateSummary?.recoveryBpm {
                WorkoutZonesSection(summary: HeartRateSummary(zoneSeconds: [:], recoveryBpm: recovery))
            }
            ForEach(exerciseOrder, id: \.self) { id in
                let exercise = ExerciseLibrary.bundled.exercise(id: id)
                Section {
                    ExerciseLink(exerciseID: id) {
                        Label(exercise?.name ?? id, systemImage: exercise?.symbol ?? "figure.mixed.cardio")
                            .symbolRenderingMode(.hierarchical)
                            .font(.headline)
                    }
                    let entries = currentWorkout.log.indices.filter { currentWorkout.log[$0].exerciseID == id }
                    if exercise?.kind == .cardio {
                        CardioHistoryRows(data: CardioHistoryData(exercise: cardioStats[id]),
                                          start: currentWorkout.summary.startedAt, end: currentWorkout.summary.endedAt, units: units)
                    }
                    if exercise?.isWeighted == true,
                       let score = ExerciseHistoryScore.strength(sets: entries.map { currentWorkout.log[$0] },
                                                                workout: currentWorkout, units: units) {
                        LabeledContent("Workout strength score", value: ExerciseHistoryScore.strengthDisplayValue(score, units: units))
                    }
                    if exercise?.isWeighted == true { ExerciseStrengthRecordRows(exerciseID: id) }
                    ForEach(Array(entries.enumerated()), id: \.element) { ordinal, index in
                        let set = currentWorkout.log[index]
                        if currentWorkout.kind != .benchmark, set.canCorrectReps || set.canCorrectWeight {
                            Button {
                                editingSet = .init(index: index, setNumber: ordinal + 1, set: set,
                                                   units: currentWorkout.replay?.units ?? currentWorkout.loggedWeightUnits ?? training.profile.units,
                                                   generation: training.generation)
                            } label: {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    Text("Set \(ordinal + 1)").foregroundStyle(.primary)
                                    Text(Self.describe(set, units: units, workout: currentWorkout))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Edit this set")
                        } else {
                            LabeledContent("Set \(ordinal + 1)", value: Self.describe(set, units: units, workout: currentWorkout))
                                .foregroundStyle(set.skipped ? .secondary : .primary)
                        }
                        if let quality = set.result?.repTimes.flatMap(RepQuality.init(repTimes:)) {
                            RepQualityRow(quality: quality, speeds: set.result?.repSpeeds)
                        }
                    }
                }
            }
        }
        .task(id: workout.id) {
            let samples = await health.heartRateSamples(from: workout.summary.startedAt, to: workout.summary.endedAt)
            guard !Task.isCancelled else { return }
            healthSamples = samples
            if training.allowsOwnerServices, currentWorkout.cardioDistance == nil, currentWorkout.route == nil,
               currentWorkout.indoorBikeSummary == nil, currentWorkout.rogueMachineSummaries == nil,
               exerciseOrder.count == 1, let id = exerciseOrder.first, ExerciseLibrary.bundled.exercise(id: id)?.kind == .cardio {
                let distance = await health.companionWorkoutDistance(from: workout.summary.startedAt, to: workout.summary.endedAt)
                if !Task.isCancelled { companionDistance = distance }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(workout.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $reviewingWeight) { WorkoutWeightReview(workout: currentWorkout) }
        .sheet(item: $editingSet) { selection in
            LoggedSetEditor(workoutID: workout.id, selection: selection)
        }
    }

    private func hasExerciseSummary(for machine: RogueEchoMachine, in stats: [String: CardioExerciseHistory]) -> Bool {
        stats[machine.exerciseID]?.machineSummary != nil || stats[machine.genericExerciseID]?.machineSummary != nil
            || (machine == .bike && stats[WorkoutEngine.rideExerciseID]?.machineSummary != nil)
    }

    static func describe(_ set: LoggedSet, units: UnitSystem, workout: CompletedWorkout? = nil) -> String {
        if set.skipped { return "Skipped" }
        var parts: [String] = []
        if let reps = set.result?.reps { parts.append(Plural.count(reps, "rep")) }
        if let seconds = set.result?.durationSeconds { parts.append(ActiveWorkoutView.clock(TimeInterval(seconds))) }
        if let weight = set.result?.weight {
            let displayed = workout?.weightForDisplay(weight, in: units) ?? weight
            parts.append("\(ActiveWorkoutView.number(displayed)) \(units.weightUnit)")
        }
        return parts.isEmpty ? "Done" : parts.joined(separator: " · ")
    }
}
