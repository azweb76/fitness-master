import SwiftUI

struct WorkoutTargetReviewButton: View {
    @EnvironmentObject private var training: TrainingStore
    let changes: [WorkoutTargetChange]
    let units: UnitSystem
    let sourceWorkoutID: UUID?
    @State private var showingReview = false
    @State private var saved = false

    var body: some View {
        if !changes.isEmpty {
            if saved {
                Label("Workout targets saved", systemImage: "checkmark.circle")
                    .foregroundStyle(DesignTokens.complete)
            } else {
                Button("Review weight and rep changes", systemImage: "square.and.pencil") {
                    showingReview = true
                }
                .buttonStyle(.bordered)
                .sheet(isPresented: $showingReview) {
                    let workout = training.data.customWorkouts.first { $0.id == sourceWorkoutID }
                    WorkoutTargetReview(changes: changes, workout: workout, units: units, generation: training.generation) {
                        saved = true
                    }
                }
            }
        }
    }
}

private struct WorkoutTargetReview: View {
    private enum Scope: Hashable { case workout, exercise }

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    let changes: [WorkoutTargetChange]
    let workout: CustomWorkout?
    let units: UnitSystem
    let generation: UUID
    let onSave: () -> Void
    @State private var scope: Scope
    @State private var weights: Set<WorkoutPosition>
    @State private var reps: Set<WorkoutPosition>
    @State private var saveFailed = false

    init(changes: [WorkoutTargetChange], workout: CustomWorkout?, units: UnitSystem, generation: UUID,
         onSave: @escaping () -> Void) {
        self.changes = changes
        self.workout = workout
        self.units = units
        self.generation = generation
        self.onSave = onSave
        let hasSavedSets = workout.map { saved in changes.contains { $0.itemIndex(in: saved) != nil } } ?? false
        _scope = State(initialValue: hasSavedSets ? .workout : .exercise)
        _weights = State(initialValue: Set(changes.filter { $0.weight != nil }.map(\.id)))
        _reps = State(initialValue: Set(changes.filter { $0.reps != nil }.map(\.id)))
    }

    private var visibleChanges: [WorkoutTargetChange] {
        guard scope == .workout, let workout else { return changes }
        return changes.filter { $0.itemIndex(in: workout) != nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let workout, changes.contains(where: { $0.itemIndex(in: workout) != nil }) {
                        Picker("Save changes to", selection: $scope) {
                            Text("This workout").tag(Scope.workout)
                            Text("Across workouts").tag(Scope.exercise)
                        }
                    }
                } footer: {
                    if scope == .workout {
                        Text("Save a different weight or rep target for each selected set in this workout.")
                    } else {
                        Text("The last selected weight and rep count for each exercise become its defaults. A saved set-specific target takes priority.")
                    }
                }
                ForEach(visibleChanges) { change in
                    Section {
                        if let value = change.weight {
                            let previous = change.previousWeight.map(ActiveWorkoutView.number) ?? "—"
                            Toggle("Weight \(previous) → \(ActiveWorkoutView.number(value)) \(units.weightUnit)",
                                   isOn: selection($weights, for: change.id))
                        }
                        if let value = change.reps, let previous = change.previousReps {
                            Toggle("Reps \(previous) → \(value)", isOn: selection($reps, for: change.id))
                        }
                    } header: {
                        let name = ExerciseLibrary.bundled.exercise(id: change.exerciseID)?.name ?? change.exerciseID
                        Text("\(name) · Set \((change.setIndex ?? change.id.set) + 1)")
                    }
                }
            }
            .navigationTitle("Save workout targets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if save() { onSave(); dismiss() }
                        else { saveFailed = true }
                    }
                    .disabled(!visibleChanges.contains { weights.contains($0.id) || reps.contains($0.id) })
                }
            }
            .alert("Couldn’t save workout targets", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func selection(_ values: Binding<Set<WorkoutPosition>>, for position: WorkoutPosition) -> Binding<Bool> {
        Binding(get: { values.wrappedValue.contains(position) }, set: { enabled in
            if enabled { values.wrappedValue.insert(position) }
            else { values.wrappedValue.remove(position) }
        })
    }

    private func save() -> Bool {
        guard !training.loadFailed, training.generation == generation else { return false }
        if scope == .workout, var workout {
            guard training.data.customWorkouts.first(where: { $0.id == workout.id }) == workout else { return false }
            for change in visibleChanges {
                guard let item = change.itemIndex(in: workout), let set = change.setIndex else { continue }
                if weights.contains(change.id), let weight = change.weight {
                    var value = ExerciseTargetDefaults()
                    value.setWeight(weight, in: units)
                    var targets = workout.items[item].weightBySet ?? [:]
                    targets[set] = units == training.profile.units ? weight : value.weight(in: training.profile.units)
                    workout.items[item].weightBySet = targets
                }
                if reps.contains(change.id), let count = change.reps {
                    var targets = workout.items[item].repsBySet ?? [:]
                    targets[set] = count
                    workout.items[item].repsBySet = targets
                }
            }
            return training.saveCustom(workout)
        }
        return training.updateProfile { profile in
            for change in changes where weights.contains(change.id) || reps.contains(change.id) {
                var saved = profile.exerciseTargetDefaults[change.exerciseID] ?? ExerciseTargetDefaults()
                if weights.contains(change.id), let weight = change.weight { saved.setWeight(weight, in: units) }
                if reps.contains(change.id), let count = change.reps { saved.reps = count }
                profile.exerciseTargetDefaults[change.exerciseID] = saved
            }
        }
    }
}
