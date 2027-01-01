import SwiftUI

/// Reps and weight, each with − and +.
struct SetInputSteppers: View {
    @Binding var inputs: SetInputs
    let units: UnitSystem
    var repsTitle: LocalizedStringKey = "Reps"
    /// A set that was done can have no reps; one that's still to come asks for at least one.
    var fewestReps = 1
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let reps = inputs.reps {
            Stepper(value: Binding(get: { inputs.reps ?? reps }, set: { inputs.reps = $0 }),
                    in: fewestReps...SetInputs.repRange.upperBound) {
                value(repsTitle, "\(reps)")
            }
        }
        if let weight = inputs.weight {
            Stepper(value: Binding(get: { inputs.weight ?? weight }, set: { inputs.weight = $0 }),
                    in: SetInputs.weightRange, step: units.weightIncrement) {
                value("Weight", "\(SetInputs.number(weight)) \(units.weightUnit)")
            }
        }
    }

    private func value(_ title: LocalizedStringKey, _ text: String) -> some View {
        // Very large text doesn't fit beside the buttons on one line, so the value goes under its name.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout())
        return layout {
            Text(title)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 1 : nil)
                .minimumScaleFactor(0.5)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: DesignTokens.spaceXS) }
            Text(verbatim: text)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The rest that's left: big enough to read from the bench, with a bar that empties.
struct RestClock: View {
    let remaining: TimeInterval
    /// The part of the rest that is left, from 1 to 0.
    let fraction: Double?
    let isWalk: Bool

    private var tint: Color { remaining <= 10 ? DesignTokens.partial : DesignTokens.accent }

    var body: some View {
        VStack(spacing: DesignTokens.spaceXS) {
            Label(isWalk ? "Walk time left" : "Rest left", systemImage: isWalk ? "figure.walk" : "timer")
                .font(.title3.weight(.semibold))
                .symbolRenderingMode(.hierarchical)
            BigNumber(text: ActiveWorkoutView.clock(remaining), scale: 1.3)
                .foregroundStyle(remaining <= 10 ? DesignTokens.partial : Color.primary)
            if let fraction {
                ProgressView(value: fraction)
                    .tint(tint)
                    .scaleEffect(y: 2)
                    .frame(maxWidth: 320)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isWalk ? Text("Walk time left") : Text("Rest left"))
        .accessibilityValue(Text(verbatim: CoachSpeech.duration(Int(remaining.rounded(.up)))))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Changes an exercise's reps and weight on the ready screen: all its sets together, or one by one.
struct SetupInputRows: View {
    let exercise: SetupExercise
    let units: UnitSystem
    /// Why this weight ("+5 lb: you hit every set last time").
    let reason: String?
    let inputs: (WorkoutPosition, WorkoutEngine.InputScope) -> Binding<SetInputs>
    @State private var showsSets: Bool

    init(exercise: SetupExercise, units: UnitSystem, reason: String?,
         inputs: @escaping (WorkoutPosition, WorkoutEngine.InputScope) -> Binding<SetInputs>) {
        self.exercise = exercise
        self.units = units
        self.reason = reason
        self.inputs = inputs
        _showsSets = State(initialValue: exercise.varies)
    }

    var body: some View {
        if !exercise.varies {
            SetInputSteppers(inputs: inputs(exercise.position, .matchingSets), units: units)
        }
        if let reason {
            Label(reason, systemImage: "wand.and.stars").font(.footnote).foregroundStyle(.secondary)
        }
        if exercise.inputs.count > 1 {
            DisclosureGroup("Set-by-set targets", isExpanded: $showsSets) {
                ForEach(exercise.inputs.indices, id: \.self) { index in
                    Text("Set \(index + 1)").font(.subheadline.weight(.semibold))
                    SetInputSteppers(inputs: inputs(WorkoutPosition(block: exercise.position.block, set: index), .thisSet), units: units)
                }
            }
        }
    }
}
