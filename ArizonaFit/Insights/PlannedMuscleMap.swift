import SwiftUI

struct PlannedMuscleMap: View {
    enum Period {
        case workout, weeklyRotation
    }

    let workload: PlannedMuscleWorkload
    let period: Period
    var onAddExercises: ((Muscle) -> Void)? = nil
    /// Edits an exercise in the workout shown. Without it, exercises open on their own.
    var onEditExercise: ((String) -> Void)? = nil

    @AppStorage("muscleMapWorkoutThreshold") private var workoutThreshold = 8
    @AppStorage("muscleMapWeeklyThreshold") private var weeklyThreshold = 16
    @State private var selectedMuscle: Muscle?
    @State private var muscleToAdd: Muscle?
    @State private var exerciseToEdit: String?

    private var threshold: Binding<Int> {
        period == .workout ? $workoutThreshold : $weeklyThreshold
    }

    var body: some View {
        let limit = max(1, threshold.wrappedValue)
        let outlined = workload.muscles(over: limit)
        Section {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                if period == .weeklyRotation {
                    Text("Average weekly sets across the rotation")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(spacing: DesignTokens.spaceLG) {
                    ForEach([true, false], id: \.self) { front in
                        BodyFigure(front: front, sets: workload.sets, volumeThreshold: limit, outlinedMuscles: outlined) {
                            selectedMuscle = $0
                        }
                    }
                }
                .frame(height: 168)
                .accessibilityHidden(true)
                Text("Tap a muscle to see its exercises.")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                HStack(spacing: DesignTokens.spaceXS) {
                    Text("0")
                    LinearGradient(
                        colors: [0, 0.25, 0.5, 0.75, 1].map {
                            BodyFigure.plannedColor(for: Double(limit) * $0, threshold: limit)
                        },
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(height: 6)
                    .clipShape(Capsule())
                    Text("\(limit)+ sets")
                }
                .font(.caption2).foregroundStyle(.secondary)
                .accessibilityHidden(true)

                if workload.sets.isEmpty {
                    Text("No mapped muscle workload in the main exercises yet.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if !outlined.isEmpty {
                    let names = workload.ranked.filter { outlined.contains($0.muscle) }.map {
                        String(localized: String.LocalizationValue($0.muscle.title))
                    }
                    let muscles = ListFormatter.localizedString(byJoining: names)
                    Label("\(muscles) above the set limit", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.medium))
                }
            }
            .padding(.vertical, DesignTokens.spaceXXS)
            .sheet(item: $selectedMuscle, onDismiss: openNext) { muscle in
                PlannedMuscleDetail(muscle: muscle, workload: workload, period: period,
                                    onAddExercises: onAddExercises == nil ? nil : {
                    muscleToAdd = muscle
                    selectedMuscle = nil
                }, onEditExercise: onEditExercise == nil ? nil : { id in
                    exerciseToEdit = id
                    selectedMuscle = nil
                })
            }

            DisclosureGroup("Sets by muscle") {
                let muscles = workload.ranked.map(\.muscle) + Muscle.allCases.filter { workload.sets[$0] == nil }
                ForEach(muscles) { muscle in
                    Button {
                        selectedMuscle = muscle
                    } label: {
                        LabeledContent {
                            Text(workload.sets[muscle, default: 0], format: .number.precision(.fractionLength(0...2)))
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        } label: {
                            Text(LocalizedStringKey(muscle.title))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Stepper(value: threshold, in: 1...100) {
                LabeledContent("High-volume threshold", value: "\(limit) sets")
            }
        } header: {
            Text("Muscle workload")
        } footer: {
            Text("Main sets count one for primary muscles and half for supporting muscles. An outline marks muscles above your threshold.")
        }
    }

    /// The muscle's sheet has to close before the next one opens.
    private func openNext() {
        if let id = exerciseToEdit {
            exerciseToEdit = nil
            onEditExercise?(id)
            return
        }
        guard let muscle = muscleToAdd else { return }
        muscleToAdd = nil
        onAddExercises?(muscle)
    }
}

private struct PlannedMuscleDetail: View {
    @Environment(\.dismiss) private var dismiss
    let muscle: Muscle
    let workload: PlannedMuscleWorkload
    let period: PlannedMuscleMap.Period
    let onAddExercises: (() -> Void)?
    let onEditExercise: ((String) -> Void)?

    var body: some View {
        let contributions = workload.contributions(to: muscle)
        NavigationStack {
            List {
                Section {
                    LabeledContent {
                        setsText(workload.sets[muscle, default: 0])
                    } label: {
                        Text(period == .workout ? "Weighted sets" : "Average weekly weighted sets")
                    }
                } footer: {
                    if muscle == .biceps {
                        Text("The total covers the long and short heads together.")
                    }
                }
                Section {
                    if contributions.isEmpty {
                        Text("No contributing exercises in the main sets.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(contributions, id: \.exerciseID) { contribution in
                        if let onEditExercise {
                            Button { onEditExercise(contribution.exerciseID) } label: {
                                contributionRow(contribution.exerciseID, sets: contribution.sets).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Edit exercise")
                        } else {
                            ExerciseLink(exerciseID: contribution.exerciseID) {
                                contributionRow(contribution.exerciseID, sets: contribution.sets)
                            }
                        }
                    }
                } header: {
                    Text("Contributing exercises")
                } footer: {
                    if muscle == .shoulders, !contributions.isEmpty {
                        Text("Deltoid labels show exercise emphasis. Set counts are for the whole shoulder.")
                    }
                }
                if let onAddExercises {
                    Section {
                        Button("Add exercises", systemImage: "plus.circle", action: onAddExercises)
                    }
                }
            }
            .navigationTitle(Text(LocalizedStringKey(muscle.title)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func contributionRow(_ id: String, sets: Double) -> some View {
        LabeledContent {
            setsText(sets)
        } label: {
            Text(ExerciseLibrary.bundled.exercise(id: id)?.name ?? id)
            if muscle == .shoulders {
                let emphasis = DeltoidRegion.emphasis(for: id).map(\.localizedName)
                if !emphasis.isEmpty {
                    Text(ListFormatter.localizedString(byJoining: emphasis))
                }
            }
        }
    }

    private func setsText(_ sets: Double) -> some View {
        Text(sets, format: .number.precision(.fractionLength(0...2))).monospacedDigit()
    }
}

private extension DeltoidRegion {
    var localizedName: String {
        switch self {
        case .front: String(localized: "Front deltoid")
        case .side: String(localized: "Side deltoid")
        case .rear: String(localized: "Rear deltoid")
        }
    }
}
