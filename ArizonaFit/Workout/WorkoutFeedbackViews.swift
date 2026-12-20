import SwiftUI

/// A one-tap rating on the saved workout. The Done button remains available if the user skips it.
struct WorkoutFeedbackCheckIn: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var editing = false
    let workoutID: UUID

    var body: some View {
        if training.data.workouts.contains(where: { $0.id == workoutID }) {
            let feedback = training.data.workoutFeedback[workoutID]?.feedback
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Text("How did it feel?")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DesignTokens.spaceXS) { choices(feedback) }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXS) { choices(feedback) }
                }
                Button(feedback == nil ? "Add effort, discomfort, or notes" : "Edit workout feedback") {
                    editing = true
                }
                .font(.subheadline)
                if feedback?.discomfort.isEmpty == false {
                    NavigationLink("Review sore spots") { SoreSpotsView() }
                        .font(.subheadline)
                }
            }
            .fmCard()
            .sheet(isPresented: $editing) {
                WorkoutFeedbackEditor(workoutID: workoutID, feedback: training.data.workoutFeedback[workoutID]?.feedback)
            }
        }
    }

    @ViewBuilder
    private func choices(_ feedback: WorkoutFeedback?) -> some View {
        ForEach(WorkoutFeedback.Difficulty.allCases) { difficulty in
            let selected = feedback?.difficulty == difficulty
            Button {
                var value = training.data.workoutFeedback[workoutID]?.feedback ?? WorkoutFeedback()
                value.difficulty = difficulty
                training.setWorkoutFeedback(value, for: workoutID)
            } label: {
                if selected {
                    Label(difficulty.title, systemImage: "checkmark")
                } else {
                    Text(difficulty.title)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

struct SavedWorkoutFeedbackSection: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var editing = false
    let workoutID: UUID

    var body: some View {
        if training.data.workouts.contains(where: { $0.id == workoutID }) {
            let feedback = training.data.workoutFeedback[workoutID]?.feedback
            Section("Workout feedback") {
                if let feedback {
                    if let difficulty = feedback.difficulty { LabeledContent("How it felt", value: difficulty.title) }
                    if let exertion = feedback.exertion {
                        LabeledContent("Session effort", value: "\(exertion.formatted()) of 10")
                    }
                    if !feedback.discomfort.isEmpty {
                        LabeledContent("Discomfort", value: SoreSpot.list(feedback.discomfort))
                        NavigationLink("Review sore spots") { SoreSpotsView() }
                    }
                    if let notes = feedback.notes { Text(notes) }
                }
                Button(feedback == nil ? "Add workout feedback" : "Edit workout feedback") { editing = true }
            }
            .sheet(isPresented: $editing) {
                WorkoutFeedbackEditor(workoutID: workoutID, feedback: training.data.workoutFeedback[workoutID]?.feedback)
            }
        }
    }
}

private struct WorkoutFeedbackEditor: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss

    let workoutID: UUID
    let editingExisting: Bool
    @State private var value: WorkoutFeedback
    @State private var confirmingRemoval = false

    init(workoutID: UUID, feedback: WorkoutFeedback?) {
        self.workoutID = workoutID
        editingExisting = feedback != nil
        _value = State(initialValue: feedback ?? WorkoutFeedback())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("How it felt", selection: $value.difficulty) {
                        Text("Not rated").tag(nil as WorkoutFeedback.Difficulty?)
                        ForEach(WorkoutFeedback.Difficulty.allCases) { difficulty in
                            Text(difficulty.title).tag(difficulty as WorkoutFeedback.Difficulty?)
                        }
                    }
                    Picker("Session effort", selection: $value.exertion) {
                        Text("Not rated").tag(nil as Int?)
                        ForEach(1...10, id: \.self) { effort in
                            Text("\(effort.formatted()) of 10").tag(effort as Int?)
                        }
                    }
                } footer: {
                    Text("Rate the whole workout from 1 (very easy) to 10 (maximum effort). Everything here is optional.")
                }
                Section {
                    NavigationLink {
                        discomfortPicker
                    } label: {
                        LabeledContent("Discomfort", value: value.discomfort.isEmpty ? String(localized: "None selected")
                                       : SoreSpot.list(value.discomfort))
                    }
                    if !value.discomfort.isEmpty {
                        NavigationLink("Review sore spots") { SoreSpotsView() }
                    }
                } footer: {
                    if !value.discomfort.isEmpty {
                        Text("Reporting discomfort records how this workout felt. Review sore spots to change which exercises are suggested.")
                    }
                }
                Section("Notes") {
                    TextField("Optional notes", text: Binding(
                        get: { value.notes ?? "" },
                        set: { value.notes = String($0.prefix(WorkoutFeedback.maximumNoteLength)) }),
                              axis: .vertical)
                        .lineLimit(3...6)
                }
                if editingExisting {
                    Section {
                        Button("Remove feedback", role: .destructive) { confirmingRemoval = true }
                    }
                }
            }
            .navigationTitle("Workout feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(value) }.disabled(value.normalized.isEmpty)
                }
            }
            .confirmationDialog("Remove this workout feedback?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                Button("Remove feedback", role: .destructive) { save(nil) }
            } message: {
                Text("Your recorded workout will stay in your history.")
            }
            .trainingSaveAlert(training)
        }
    }

    private var discomfortPicker: some View {
        List {
            ForEach(SoreSpot.allCases) { spot in
                Toggle(isOn: Binding(
                    get: { value.discomfort.contains(spot) },
                    set: { on in
                        if on { value.discomfort.insert(spot) }
                        else { value.discomfort.remove(spot) }
                    })) {
                        Label(LocalizedStringKey(spot.title), systemImage: spot.symbol)
                    }
            }
        }
        .navigationTitle("Discomfort")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save(_ value: WorkoutFeedback?) {
        if training.setWorkoutFeedback(value, for: workoutID) {
            dismiss()
        } else if training.saveError == nil {
            training.saveError = String(localized: "Couldn’t save workout feedback.")
        }
    }
}
