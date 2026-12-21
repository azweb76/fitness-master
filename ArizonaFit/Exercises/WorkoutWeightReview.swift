import SwiftUI

struct WorkoutWeightReview: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    let workout: CompletedWorkout
    @State private var selection: UnitSystem?

    init(workout: CompletedWorkout) {
        self.workout = workout
        _selection = State(initialValue: workout.weightUnitsReviewedAt == nil ? nil : workout.loggedWeightUnits)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Original units", selection: $selection) {
                        Text("Choose units").tag(nil as UnitSystem?)
                        Text("Pounds (lb)").tag(UnitSystem.imperial as UnitSystem?)
                        Text("Kilograms (kg)").tag(UnitSystem.metric as UnitSystem?)
                    }
                } footer: {
                    Text("Choose the units you used when you entered these weights. If you’re unsure, cancel and review another workout.")
                }
                Section("Originally entered") {
                    ForEach(Array(workout.log.enumerated()), id: \.offset) { _, set in
                        if !set.skipped, let weight = set.result?.weight {
                            let exercise = ExerciseLibrary.bundled.exercise(id: set.exerciseID)?.name ?? set.exerciseID
                            LabeledContent(exercise, value: ActiveWorkoutView.number(weight))
                        }
                    }
                }
            }
            .navigationTitle("Review weight units")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let selection, training.reviewWeightUnits(selection, for: workout.id) { dismiss() }
                    }
                    .disabled(selection == nil)
                }
            }
        }
    }
}
