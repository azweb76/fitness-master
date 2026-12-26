import SwiftUI

struct LoggedSetEditor: View {
    struct Selection: Identifiable {
        let index: Int
        let setNumber: Int
        let set: LoggedSet
        let units: UnitSystem
        let generation: UUID
        var id: Int { index }
    }

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    let workoutID: UUID
    let selection: Selection
    @State private var repsText: String
    @State private var weightText: String
    @State private var saveFailed = false

    init(workoutID: UUID, selection: Selection) {
        self.workoutID = workoutID
        self.selection = selection
        _repsText = State(initialValue: Self.repsText(selection.set.result?.reps))
        _weightText = State(initialValue: Self.weightText(selection.set.result?.weight))
    }

    private static func repsText(_ value: Int?) -> String { value?.formatted(.number.grouping(.never)) ?? "" }
    private static func weightText(_ value: Double?) -> String {
        value?.formatted(.number.grouping(.never).precision(.fractionLength(0...10))) ?? ""
    }

    private var reps: Int? {
        if repsText == Self.repsText(selection.set.result?.reps) { return selection.set.result?.reps }
        return try? IntegerFormatStyle<Int>.number.parseStrategy.parse(repsText)
    }

    private var weight: Double? {
        if weightText == Self.weightText(selection.set.result?.weight) { return selection.set.result?.weight }
        return try? FloatingPointFormatStyle<Double>.number.parseStrategy.parse(weightText)
    }

    private var canSave: Bool {
        (reps != selection.set.result?.reps || weight != selection.set.result?.weight)
            && (reps != nil || repsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && (weight != nil || weightText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && (reps.map((0...1000).contains) ?? true)
            && (weight.map({ $0.isFinite && (0...1000).contains($0) }) ?? true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        let name = ExerciseLibrary.bundled.exercise(id: selection.set.exerciseID)?.name ?? selection.set.exerciseID
                        Text(name).font(.headline)
                        Text("Set \(selection.setNumber)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Section {
                    if selection.set.canCorrectReps {
                        LabeledContent("Reps") {
                            TextField("—", text: $repsText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .accessibilityLabel("Reps")
                        }
                    }
                    if selection.set.canCorrectWeight {
                        LabeledContent("Weight (\(selection.units.weightUnit))") {
                            TextField("—", text: $weightText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .accessibilityLabel("Weight (\(selection.units.weightUnit))")
                        }
                    }
                }
            }
            .navigationTitle("Edit set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if training.correctLoggedSet(in: workoutID, at: selection.index, expected: selection.set,
                                                     generation: selection.generation, reps: reps, weight: weight,
                                                     units: selection.units) {
                            dismiss()
                        } else {
                            saveFailed = true
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .alert("Couldn’t update the set", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(training.saveError ?? String(localized: "Reopen the workout to edit the latest set details."))
            }
        }
        .presentationDetents([.medium, .large])
    }
}
