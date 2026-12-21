import SwiftUI

/// Replaces jumping and running across workout sources.
struct LowImpactToggle: View {
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        Toggle(isOn: Binding(get: { training.profile.lowImpact },
                             set: { on in training.updateProfile { $0.lowImpact = on } })) {
            Label("Low impact", systemImage: "figure.walk")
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
                ExerciseSubstitutionRow(exercise: library.exercise(id: change.from), originalID: change.from,
                                        replacement: library.exercise(id: change.to)?.name ?? change.to)
                if let preferredID = change.unavailablePreferredReplacement,
                   let preferred = library.exercise(id: preferredID) {
                    Text("Your saved choice, \(preferred.name), needs equipment that isn’t available at this workout location.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Low-impact substitutions")
        } footer: {
            Text("Low Impact is on in Settings.")
        }
    }
}

struct SpinalLoadChangesSection: View {
    let changes: [EquipmentPrescription.Change]
    let library: ExerciseLibrary

    var body: some View {
        Section("Low spinal load substitutions") {
            ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                ExerciseSubstitutionRow(exercise: library.exercise(id: change.from), originalID: change.from,
                                        replacement: change.to.map { library.exercise(id: $0)?.name ?? $0 })
            }
        }
    }
}

private struct ExerciseSubstitutionRow: View {
    let exercise: Exercise?
    let originalID: String
    let replacement: String?

    var body: some View {
        if let exercise {
            NavigationLink {
                ExerciseDetailView(exercise: exercise, showsReplacementSettings: true)
            } label: {
                substitutionLabel
            }
        } else {
            substitutionLabel
        }
    }

    @ViewBuilder
    private var substitutionLabel: some View {
        let original = exercise?.name ?? originalID
        if let replacement {
            Label("\(original) replaced with \(replacement)", systemImage: "arrow.left.arrow.right")
        } else {
            Text("\(original) left out")
        }
    }
}

struct MovementSubstitutionSections: View {
    let prescription: EquipmentPrescription
    var library: ExerciseLibrary = .bundled

    var body: some View {
        if !prescription.lowImpactChanges.isEmpty {
            LowImpactChangesSection(changes: prescription.lowImpactChanges, library: library)
        }
        if !prescription.spinalLoadChanges.isEmpty {
            SpinalLoadChangesSection(changes: prescription.spinalLoadChanges, library: library)
        }
    }
}
