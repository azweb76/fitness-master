import SwiftUI

/// A row that opens an exercise's detail screen (form notes, how it helps, demo video).
/// Falls back to plain content for an unknown id.
struct ExerciseLink<Content: View>: View {
    let exerciseID: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let exercise = ExerciseLibrary.bundled.exercise(id: exerciseID) {
            NavigationLink {
                ExerciseDetailView(exercise: exercise)
            } label: {
                content()
            }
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

/// Exercise details in a sheet with a Done button. The workout behind it keeps running.
struct ExerciseDetailSheet: View {
    let exercise: Exercise
    var workoutStatus: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ExerciseDetailView(exercise: exercise)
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
    @State private var reviewingWeight = false
    let workout: CompletedWorkout
    let units: UnitSystem

    private var currentWorkout: CompletedWorkout {
        training.data.workouts.first { $0.id == workout.id } ?? workout
    }

    private var exerciseOrder: [String] {
        var seen = Set<String>()
        return workout.log.map(\.exerciseID).filter { seen.insert($0).inserted }
    }

    var body: some View {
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
            if workout.kind != .benchmark { SavedWorkoutFeedbackSection(workoutID: workout.id) }
            if let route = workout.route, !route.isEmpty {
                WorkoutRouteSection(workout: workout, route: route, units: units)
            }
            WorkoutHeartRateSection(start: workout.summary.startedAt, end: workout.summary.endedAt, saved: workout.heartRate)
            if let zones = workout.heartRateSummary { WorkoutZonesSection(summary: zones) }
            ForEach(exerciseOrder, id: \.self) { id in
                let exercise = ExerciseLibrary.bundled.exercise(id: id)
                Section {
                    ExerciseLink(exerciseID: id) {
                        Label(exercise?.name ?? id, systemImage: exercise?.symbol ?? "figure.mixed.cardio")
                            .symbolRenderingMode(.hierarchical)
                            .font(.headline)
                    }
                    ForEach(Array(workout.log.filter { $0.exerciseID == id }.enumerated()), id: \.offset) { index, set in
                        LabeledContent("Set \(index + 1)", value: Self.describe(set, units: units, workout: currentWorkout))
                            .foregroundStyle(set.skipped ? .secondary : .primary)
                        if let quality = set.result?.repTimes.flatMap(RepQuality.init(repTimes:)) {
                            RepQualityRow(quality: quality, speeds: set.result?.repSpeeds)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(workout.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $reviewingWeight) { WorkoutWeightReview(workout: currentWorkout) }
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
