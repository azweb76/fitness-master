import SwiftUI

struct SupersetEditor: View {
    @Binding var workout: CustomWorkout
    let groupID: UUID
    let units: UnitSystem
    let locationID: String

    @Environment(\.dismiss) private var dismiss
    @State private var editMode = EditMode.inactive
    @State private var roundsText = ""
    @State private var editingItem: CustomItem?

    private var block: CustomWorkoutBlock? { workout.exerciseBlocks.first { $0.superset?.id == groupID } }
    private var validRounds: Int? {
        Int(roundsText).flatMap { CustomSuperset.roundRange.contains($0) ? $0 : nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let block, let group = block.superset {
                    Section {
                        Toggle("Unlimited rounds", isOn: Binding(
                            get: { self.block?.superset?.unlimitedRounds == true },
                            set: { workout.updateSuperset(groupID, unlimitedRounds: $0) }
                        ))
                        if group.unlimitedRounds != true {
                            LabeledContent("Rounds") {
                                TextField("Rounds", text: $roundsText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                            }
                            .onAppear { roundsText = String(group.rounds) }
                            .onChange(of: validRounds) { _, rounds in
                                if let rounds, rounds != self.block?.superset?.rounds {
                                    workout.updateSuperset(groupID, rounds: rounds)
                                }
                            }
                        }
                        DurationPicker("Rest", seconds: Binding(
                            get: { self.block?.superset?.restSeconds ?? group.restSeconds },
                            set: { workout.updateSuperset(groupID, restSeconds: $0) }
                        ), steps: .rest)
                    } footer: {
                        if group.unlimitedRounds == true {
                            Text("Repeat until you tap End rounds during the workout.")
                        } else if validRounds == nil {
                            Text("Enter a round count from 1 to \(CustomSuperset.roundRange.upperBound).")
                        } else {
                            Text("Do one set of each exercise in order, then rest before the next round.")
                        }
                    }
                    Section("Exercises") {
                        ForEach(block.items) { item in
                            Button { editingItem = item } label: {
                                HStack {
                                    Text(ExerciseLibrary.bundled.exercise(id: item.exerciseID)?.name ?? item.exerciseID)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                                .buttonStyle(.plain)
                                .accessibilityHint("Edit exercise")
                                .swipeActions(edge: .trailing) {
                                    Button("Delete", role: .destructive) {
                                        workout.removeExercises([item.id])
                                        if self.block == nil { dismiss() }
                                    }
                                }
                        }
                        .onMove { offsets, destination in
                            var ids = block.items.map(\.id)
                            guard offsets.allSatisfy(ids.indices.contains), (0...ids.count).contains(destination) else { return }
                            ids.move(fromOffsets: offsets, toOffset: destination)
                            workout.reorderSuperset(groupID, orderedIDs: ids)
                        }
                    }
                    Section {
                        Button("Ungroup exercises", systemImage: "rectangle.stack.badge.minus") {
                            workout.ungroupSuperset(groupID)
                            dismiss()
                        }
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .sheet(item: $editingItem, onDismiss: { if block == nil { dismiss() } }) { item in
                CustomItemSheet(workout: $workout, originalItem: item, units: units, locationID: locationID)
            }
            .navigationTitle("Edit Superset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if (block?.items.count ?? 0) > 1 {
                    ToolbarItem(placement: .topBarLeading) { EditButton() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(block?.superset?.unlimitedRounds != true && validRounds == nil)
                }
            }
        }
    }
}

struct ExerciseDurationEditor: View {
    @Binding var duration: Int
    @State private var showingEditor = false

    var body: some View {
        DurationPicker("Time", seconds: $duration, steps: .exerciseTime) { showingEditor = true }
        .sheet(isPresented: $showingEditor) {
            DurationInput(duration: $duration)
        }
    }
}

private struct DurationInput: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var duration: Int
    @State private var minutes: String
    @State private var seconds: String

    init(duration: Binding<Int>) {
        _duration = duration
        _minutes = State(initialValue: String(duration.wrappedValue / 60))
        _seconds = State(initialValue: String(duration.wrappedValue % 60))
    }

    private var total: Int? {
        guard let minutes = Int(minutes.isEmpty ? "0" : minutes),
              let seconds = Int(seconds.isEmpty ? "0" : seconds),
              (0...(CustomItem.customDurationRange.upperBound / 60)).contains(minutes),
              (0..<60).contains(seconds) else { return nil }
        let total = minutes * 60 + seconds
        return CustomItem.customDurationRange.contains(total) ? total : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("Minutes") {
                    TextField("Minutes", text: $minutes)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Seconds") {
                    TextField("Seconds", text: $seconds)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
            }
            .navigationTitle("Exercise time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        guard let total else { return }
                        duration = total
                        dismiss()
                    }
                    .disabled(total == nil)
                }
            }
        }
    }
}
