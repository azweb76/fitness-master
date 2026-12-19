import SwiftUI

/// "Low impact only": swaps jumps and runs for joint-friendly moves in HIIT classes and every other workout.
struct LowImpactToggle: View {
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        Toggle(isOn: Binding(get: { training.profile.lowImpact },
                             set: { on in training.updateProfile { $0.lowImpact = on } })) {
            Label("Low impact only", systemImage: "figure.walk")
        }
    }
}

/// On the workout preview: the high-impact moves that were swapped.
struct LowImpactChangesSection: View {
    let changes: [LowImpact.Change]
    let library: ExerciseLibrary

    var body: some View {
        Section {
            ForEach(changes) { change in
                let from = library.exercise(id: change.from)?.name ?? change.from
                Label("\(from) → \(library.exercise(id: change.to)?.name ?? change.to)", systemImage: "arrow.left.arrow.right")
            }
        } header: {
            Text("Low impact")
        } footer: {
            Text("No jumping or running: a foot stays on the floor. Turn this off in Settings.")
        }
    }
}
