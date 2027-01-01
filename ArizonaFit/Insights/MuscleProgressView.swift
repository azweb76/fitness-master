import Charts
import SwiftUI

struct MuscleHeatMapSection: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var selectedMuscle: Muscle?
    private let weeks = 4

    var body: some View {
        let balance = MuscleBalance(workouts: training.insightWorkouts)
        Section {
            if training.isShowingSampleData {
                Label("Sample data preview", systemImage: "eye").foregroundStyle(.secondary)
            }
            MuscleHeatMap(sets: balance.weeklyAverage(weeks: weeks, now: .now)) {
                selectedMuscle = $0
            }
            NavigationLink("All muscles") { MuscleMapView() }
        } header: {
            Text("Muscle heat map")
        } footer: {
            Text("Colors show average weekly sets over the last 4 weeks. Main muscles count a full set and supporting muscles count half.")
        }
        .sheet(item: $selectedMuscle) { muscle in
            MuscleProgressView(muscle: muscle, weeks: weeks)
        }
    }
}

struct MuscleProgressView: View {
    private struct Input: Equatable, Sendable {
        let profile: UUID
        let muscle: Muscle
        let weeks: Int
        let units: UnitSystem
        let workouts: [CompletedWorkout]
        let previewsSampleData: Bool
        let day: Date
    }

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var weeks: Int
    @State private var loaded: (input: Input, progress: MuscleProgress)?
    @ScaledMetric(relativeTo: .body) private var chartHeight = 184.0
    let muscle: Muscle

    init(muscle: Muscle, weeks: Int) {
        self.muscle = muscle
        self._weeks = State(initialValue: weeks)
    }

    var body: some View {
        let units = training.profile.units
        let previewsSampleData = training.isShowingSampleData
        let input = Input(profile: training.generation, muscle: muscle, weeks: weeks, units: units,
                          workouts: previewsSampleData ? [] : training.data.workouts,
                          previewsSampleData: previewsSampleData, day: Calendar.current.startOfDay(for: .now))
        NavigationStack {
            List {
                Section {
                    if previewsSampleData {
                        Label("Sample data preview", systemImage: "eye").foregroundStyle(.secondary)
                    }
                    MusclePeriodPicker(weeks: $weeks)
                }
                if let loaded, loaded.input == input {
                    details(loaded.progress, units: units)
                } else {
                    ProgressView("Loading training stats…")
                }
            }
            .navigationTitle(Text(LocalizedStringKey(muscle.title)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task(id: input) {
            let progress = await Task.detached(priority: .userInitiated) {
                let now = Date()
                let workouts = input.previewsSampleData ? SampleData.workouts(now: now) : input.workouts
                return MuscleProgress(muscle: input.muscle, workouts: workouts, weeks: input.weeks,
                                      now: now, units: input.units)
            }.value
            guard !Task.isCancelled, input.profile == training.generation else { return }
            loaded = (input, progress)
        }
    }

    @ViewBuilder
    private func details(_ progress: MuscleProgress, units: UnitSystem) -> some View {
        if progress.workoutCount == 0 {
            Text("No sets logged for this muscle in this period.")
                .foregroundStyle(.secondary)
        } else {
            Section {
                LabeledContent("Workouts", value: progress.workoutCount.formatted())
                MuscleProgressTotals(totals: progress.totals, units: units)
            } header: {
                Text("Training totals")
            } footer: {
                Text("Totals include exercises that work this muscle directly or as a supporting muscle.")
            }
            densitySection(days: progress.days, units: units)
            Section("Contributing exercises") {
                ForEach(progress.exercises) { entry in
                    DisclosureGroup {
                        MuscleProgressTotals(totals: entry.totals, units: units)
                        ExerciseLink(exerciseID: entry.exercise.id) { Label("Edit exercise", systemImage: "slider.horizontal.3") }
                    } label: {
                        LabeledContent(entry.exercise.name, value: Plural.count(entry.totals.sets, "set"))
                    }
                }
            }
        }
    }

    private func densitySection(days: [MuscleProgress.Day], units: UnitSystem) -> some View {
        Section {
            if days.isEmpty {
                Text("Log a set with reps, weight, and set time to see this trend.")
                    .foregroundStyle(.secondary)
            } else {
                Text("\(units.weightUnit) × reps per minute of set time")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Chart(days) { day in
                    LineMark(x: .value("Date", day.date), y: .value("Load per minute", day.loadPerMinute))
                        .foregroundStyle(DesignTokens.accent)
                    PointMark(x: .value("Date", day.date), y: .value("Load per minute", day.loadPerMinute))
                        .foregroundStyle(DesignTokens.accent)
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) {
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day(),
                                       collisionResolution: .greedy(minimumSpacing: 8), orientation: .horizontal)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                        AxisGridLine()
                        AxisValueLabel(collisionResolution: .greedy(minimumSpacing: 4))
                    }
                }
                .frame(height: chartHeight)
                .accessibilityLabel("Load per minute by training day")
            }
        } header: {
            Text("Load per minute")
        } footer: {
            Text("For each day, add up reps × weight for weighted sets with a set time, then divide by their total minutes. Rest between sets is excluded. Quick logs may use estimated set times.")
        }
    }
}

private struct MuscleProgressTotals: View {
    let totals: MuscleProgress.Totals
    let units: UnitSystem

    var body: some View {
        LabeledContent("Completed sets", value: totals.sets.formatted())
        LabeledContent("Total reps", value: totals.reps.formatted())
        LabeledContent {
            Text("\(totals.load, format: .number.precision(.fractionLength(0...1))) \(units.weightUnit)")
        } label: {
            Text("Total weight lifted")
        }
        LabeledContent {
            Text(Duration.seconds(totals.setSeconds), format: .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated))
        } label: {
            Text("Time doing sets")
        }
    }
}
