import SwiftUI

struct TodayLogButton: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var selection: LogKind?

    private enum LogKind: String, Identifiable {
        case exercise, hydration

        var id: Self { self }
    }

    var body: some View {
        Menu {
            Button("Log exercise", systemImage: "figure.strengthtraining.traditional") { selection = .exercise }
            if training.allowsOwnerServices {
                Button("Log hydration", systemImage: "drop") { selection = .hydration }
            }
        } label: {
            TodayLinkRow(title: "Log", symbol: "plus.circle")
        }
        .accessibilityIdentifier("today.log")
        .sheet(item: $selection) { selection in
            switch selection {
            case .exercise: TodayQuickLogView()
            case .hydration: TodayHydrationLogView()
            }
        }
    }
}

private struct TodayQuickLogView: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var exercise: Exercise?
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    @State private var sets = 1
    @State private var reps: Int? = 10
    @State private var seconds: Int? = 60
    @State private var weight: Double?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                if let exercise {
                    Button {
                        self.exercise = nil
                    } label: {
                        let name = exercise.displayName(with: training.profile.equipment)
                        LabeledContent("Exercise", value: String(localized: String.LocalizationValue(name)))
                    }
                } else {
                    exerciseSearch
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
            .disabled(saving)
            .navigationTitle("Log exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView().accessibilityLabel("Saving exercise")
                    } else {
                        Button("Save", action: save).disabled(!canSave)
                    }
                }
            }
            .trainingSaveAlert(training)
        }
        .interactiveDismissDisabled(saving)
    }

    private var exerciseSearch: some View {
        let matches = ExerciseFilter(search: search).results(equipment: training.profile.equipment)
        return Section {
            TextField("Search exercise or muscle", text: $search)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
                .onAppear { searchFocused = true }
            if matches.isEmpty {
                ContentUnavailableView.search(text: search)
            }
            ForEach(matches) { exercise in
                Button {
                    self.exercise = exercise
                    searchFocused = false
                } label: {
                    ExerciseRow(exercise: exercise, ownedEquipment: training.profile.equipment)
                }
                .foregroundStyle(.primary)
            }
        }
    }

    private var canSave: Bool {
        guard let exercise else { return false }
        if exercise.isWeighted, let weight, !weight.isFinite || weight < 0 { return false }
        if exercise.metric == .duration { return seconds.map { (1...7200).contains($0) } ?? false }
        return reps.map { (1...1000).contains($0) } ?? false
    }

    private func save() {
        guard !saving, canSave, let exercise else { return }
        let workout = QuickLog.workout(exercise: exercise, sets: sets,
                                       reps: exercise.metric == .reps ? reps : nil,
                                       seconds: exercise.metric == .duration ? seconds : nil,
                                       weight: exercise.isWeighted ? weight : nil, endingAt: Date())
        saving = true
        Task {
            let saved = await training.recordInBackground(workout)
            saving = false
            if saved { dismiss() }
        }
    }
}
