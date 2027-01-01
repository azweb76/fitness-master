import SwiftUI

/// The exercises left in a workout, to do one now and give the current muscles longer to rest.
struct ExerciseChoiceView: View {
    let engine: WorkoutEngine
    let library: ExerciseLibrary
    let onChoose: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(engine.exerciseChoices, id: \.lowerBound) { range in
                        Button { onChoose(range.lowerBound) } label: { row(range) }
                            .buttonStyle(.plain)
                    }
                } footer: {
                    Text("Nothing is skipped. You’ll come back to the exercise you left when this one is done.")
                }
            }
            .navigationTitle("Choose an exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ range: Range<Int>) -> some View {
        let muscles = primaryMuscles(range)
        return VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            ForEach(range, id: \.self) { block in
                let id = engine.plan.blocks[block].exerciseID
                HStack {
                    Text(library.exercise(id: id)?.name ?? id).font(.headline)
                    Spacer()
                    Text("Sets left: \(engine.setsLeft(inBlock: block))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if !muscles.isEmpty {
                Text(Muscle.allCases.filter(muscles.contains).map { String(localized: String.LocalizationValue($0.title)) }
                    .formatted(.list(type: .and)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !muscles.isDisjoint(with: currentMuscles) {
                Label("Works the same muscles", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.partial)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var currentMuscles: Set<Muscle> { engine.currentBlockRange.map(primaryMuscles) ?? [] }

    private func primaryMuscles(_ range: Range<Int>) -> Set<Muscle> {
        range.reduce(into: []) { muscles, block in
            guard let exercise = library.exercise(id: engine.plan.blocks[block].exerciseID) else { return }
            muscles.formUnion(ExerciseFilter.primaryMuscles(of: exercise))
        }
    }
}
