import SwiftUI

struct SupersetEditor: View {
    @Binding var workout: CustomWorkout
    let groupID: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var editMode = EditMode.inactive

    private var block: CustomWorkoutBlock? { workout.exerciseBlocks.first { $0.superset?.id == groupID } }

    var body: some View {
        NavigationStack {
            Form {
                if let block, let group = block.superset {
                    Section {
                        Stepper("Rounds: \(group.rounds)", value: Binding(
                            get: { self.block?.superset?.rounds ?? group.rounds },
                            set: { workout.updateSuperset(groupID, rounds: $0) }
                        ), in: CustomItem.setRange)
                        Stepper("Rest: \(group.restSeconds) s", value: Binding(
                            get: { self.block?.superset?.restSeconds ?? group.restSeconds },
                            set: { workout.updateSuperset(groupID, restSeconds: $0) }
                        ), in: CustomItem.restRange, step: 15)
                    } footer: {
                        Text("Do one set of each exercise in order, then rest before the next round.")
                    }
                    Section("Exercises") {
                        ForEach(block.items) { item in
                            Text(ExerciseLibrary.bundled.exercise(id: item.exerciseID)?.name ?? item.exerciseID)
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
            .navigationTitle("Edit Superset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if (block?.items.count ?? 0) > 1 {
                    ToolbarItem(placement: .topBarLeading) { EditButton() }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
