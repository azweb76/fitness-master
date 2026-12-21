import SwiftUI

struct TodayLogExerciseButton: View {
    @State private var logging = false

    var body: some View {
        Button {
            logging = true
        } label: {
            TodayLinkRow(title: "Log exercise", symbol: "plus.circle")
        }
        .accessibilityIdentifier("today.logExercise")
        .sheet(isPresented: $logging) { TodayQuickLogView() }
    }
}

private struct TodayQuickLogView: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var exercise: Exercise?
    @State private var sets = 1
    @State private var reps: Int? = 10
    @State private var seconds: Int? = 60
    @State private var weight: Double?

    var body: some View {
        NavigationStack {
            Form {
                NavigationLink {
                    TodayLogExercisePicker(selection: $exercise)
                } label: {
                    LabeledContent {
                        if let exercise { Text(LocalizedStringKey(exercise.name)) }
                    } label: {
                        Text("Choose exercise")
                    }
                }
                if let exercise {
                    Section {
                        Stepper("Sets: \(sets.formatted())", value: $sets, in: 1...20)
                        if exercise.metric == .duration {
                            TextField("Seconds per set", value: $seconds, format: .number)
                                .keyboardType(.numberPad)
                        } else {
                            TextField("Reps per set", value: $reps, format: .number)
                                .keyboardType(.numberPad)
                        }
                        if exercise.isWeighted {
                            TextField("Weight (\(training.profile.units.weightUnit))", value: $weight, format: .number)
                                .keyboardType(.decimalPad)
                        }
                    } footer: {
                        Text("Adds the exercise to your workout history and daily goal.")
                    }
                }
            }
            .navigationTitle("Log exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave)
                }
            }
            .trainingSaveAlert(training)
        }
    }

    private var canSave: Bool {
        guard let exercise else { return false }
        if exercise.isWeighted, let weight, !weight.isFinite || weight < 0 { return false }
        if exercise.metric == .duration { return seconds.map { (1...7200).contains($0) } ?? false }
        return reps.map { (1...1000).contains($0) } ?? false
    }

    private func save() {
        guard canSave, let exercise else { return }
        let workout = QuickLog.workout(exercise: exercise, sets: sets,
                                       reps: exercise.metric == .reps ? reps : nil,
                                       seconds: exercise.metric == .duration ? seconds : nil,
                                       weight: exercise.isWeighted ? weight : nil, endingAt: Date())
        if training.record(workout) { dismiss() }
    }
}

private struct TodayLogExercisePicker: View {
    @Binding var selection: Exercise?
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var matches: [Exercise] {
        let exercises = ExerciseLibrary.bundled.exercises
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return exercises.filter {
            query.isEmpty || String(localized: String.LocalizationValue($0.name)).localizedStandardContains(query)
        }
        .sorted {
            let a = String(localized: String.LocalizationValue($0.name))
            let b = String(localized: String.LocalizationValue($1.name))
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }

    var body: some View {
        List(matches) { exercise in
            Button {
                selection = exercise
                dismiss()
            } label: {
                Label(LocalizedStringKey(exercise.name), systemImage: exercise.symbol)
            }
        }
        .overlay {
            if matches.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, prompt: "Exercise")
        .navigationTitle("Choose exercise")
        .navigationBarTitleDisplayMode(.inline)
    }
}
