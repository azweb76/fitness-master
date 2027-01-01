import SwiftUI
import WatchKit

/// What the watch shows during a workout, whether it runs here or on the iPhone.

/// The rest that's left, as large as the watch allows, with a bar that empties.
struct WatchRestClock: View {
    let moment: WorkoutMoment
    let now: Date
    var isDimmed = false
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 62

    private var remaining: TimeInterval { moment.remaining(at: now) ?? 0 }
    private var title: LocalizedStringKey { moment.rest?.isWalk == true ? "Walk time left" : "Rest left" }
    private var tint: Color { remaining <= 10 ? .orange : .green }

    var body: some View {
        VStack(spacing: 2) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(WatchWorkoutView.clock(remaining))
                .font(.system(size: isDimmed ? size * 1.1 : size, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(isDimmed ? Color.white : tint)
            if !isDimmed, let fraction = moment.restFraction(at: now) {
                ProgressView(value: fraction).tint(tint).padding(.horizontal, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(Duration.seconds(Int(remaining.rounded(.up))),
                                 format: .units(allowed: [.minutes, .seconds], width: .wide)))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Wrist down: only what's worth a glance, in large type and without buttons.
struct WatchDimmedMoment: View {
    let moment: WorkoutMoment
    let name: String
    let units: UnitSystem
    let now: Date

    var body: some View {
        VStack(spacing: 4) {
            if moment.rest != nil {
                WatchRestClock(moment: moment, now: now, isDimmed: true)
                Text("Next: \(name)").font(.footnote).lineLimit(1).minimumScaleFactor(0.8)
            } else {
                Text(name).font(.headline).lineLimit(2).multilineTextAlignment(.center)
                if let remaining = moment.remaining(at: now) {
                    Text(WatchWorkoutView.clock(remaining)).font(.system(.largeTitle, design: .rounded).monospacedDigit())
                }
            }
            let values = moment.inputs.text(in: units)
            if !values.isEmpty {
                Text(verbatim: values).font(.system(.title3, design: .rounded).monospacedDigit())
                    .accessibilityLabel(Text(verbatim: moment.inputs.spokenText(in: units)))
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// "Set 2 of 4" or "Round 3".
struct WatchSetCount: View {
    let moment: WorkoutMoment

    var body: some View {
        if let round = moment.openRound {
            Text("Round \(round)")
        } else {
            Text("Set \(moment.position.set + 1) of \(moment.setCount)")
        }
    }
}

/// The reps and weight, as a button that opens the editor.
struct WatchInputsButton: View {
    let inputs: SetInputs
    let units: UnitSystem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(verbatim: inputs.text(in: units))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Image(systemName: "slider.horizontal.3").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(Text(verbatim: inputs.spokenText(in: units)))
        .accessibilityHint(inputs.weight == nil ? Text("Changes the reps") : Text("Changes the reps and weight"))
    }
}

/// The rest screen: the time left, what comes next with its reps and weight to change, and more rest or none.
struct WatchRestView<Extra: View>: View {
    let moment: WorkoutMoment
    let name: String
    let units: UnitSystem
    let now: Date
    /// Values shown in place of the moment's own, while a change is on its way to the iPhone.
    let inputs: SetInputs
    var isDisabled = false
    let edit: () -> Void
    let addRest: () -> Void
    let skip: () -> Void
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                WatchRestClock(moment: moment, now: now)
                VStack(spacing: 0) {
                    Text("Next: \(name)").font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                    WatchSetCount(moment: moment).font(.footnote).foregroundStyle(.secondary)
                }
                if inputs.text(in: units).isEmpty {
                    WatchTargetText(target: moment.target).font(.footnote)
                } else {
                    WatchInputsButton(inputs: inputs, units: units, action: edit)
                }
                HStack {
                    Button("+15 s", action: addRest)
                    Button("Skip", action: skip)
                }
                .font(.footnote)
                .disabled(isDisabled)
                WatchExerciseCue(exerciseID: moment.exerciseID)
                extra()
            }
            .multilineTextAlignment(.center)
        }
    }
}

/// What a set without a number of reps asks for.
struct WatchTargetText: View {
    let target: SetTarget

    var body: some View {
        switch target {
        case .reps(let reps): Text("\(reps) reps")
        case .duration(let seconds): Text(verbatim: WatchWorkoutView.clock(Double(seconds)))
        case .maxReps: Text("Max reps")
        case .maxDuration: Text("Max hold")
        case .repsInTime(let seconds): Text("Reps in \(WatchWorkoutView.clock(Double(seconds)))")
        }
    }
}

/// The exercise's first form cue.
struct WatchExerciseCue: View {
    let exerciseID: String

    var body: some View {
        if let cue = ExerciseLibrary.bundled.exercise(id: exerciseID)?.cues.first {
            Text(cue).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

/// Which set the editor changes.
struct WatchInputsEdit: Identifiable, Equatable {
    let position: WorkoutPosition
    let name: String
    var scope = WorkoutEngine.InputScope.matchingSets
    /// One set of an exercise whose sets differ.
    var setNumber: Int?

    var id: WorkoutPosition { position }
}

/// Before a workout with weights: check and change them, then press Start. Nothing runs until then.
struct WatchReadyView: View {
    let exercises: [SetupExercise]
    let units: UnitSystem
    var canStart = true
    /// The values to show for a set, which may be newer than the list's.
    let inputs: (WorkoutPosition, SetInputs) -> SetInputs
    let edit: (WatchInputsEdit) -> Void
    let start: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text("Get your weights ready").font(.headline)
                startButton
                ForEach(exercises) { exercise in
                    let name = ExerciseLibrary.bundled.exercise(id: exercise.exerciseID)?.name ?? exercise.exerciseID
                    VStack(spacing: 2) {
                        Text(name).font(.subheadline.weight(.semibold))
                        if exercise.varies {
                            ForEach(exercise.inputs.indices, id: \.self) { index in
                                let position = WorkoutPosition(block: exercise.position.block, set: index)
                                Text("Set \(index + 1)").font(.footnote).foregroundStyle(.secondary)
                                WatchInputsButton(inputs: inputs(position, exercise.inputs[index]), units: units) {
                                    edit(WatchInputsEdit(position: position, name: name, scope: .thisSet, setNumber: index + 1))
                                }
                            }
                        } else if let first = exercise.inputs.first {
                            Group {
                                if exercise.inputs.count == 1 { Text("1 set") } else { Text("\(exercise.inputs.count) sets") }
                            }
                            .font(.footnote).foregroundStyle(.secondary)
                            WatchInputsButton(inputs: inputs(exercise.position, first), units: units) {
                                edit(WatchInputsEdit(position: exercise.position, name: name))
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                if exercises.count > 1 { startButton }
            }
            .multilineTextAlignment(.center)
        }
    }

    private var startButton: some View {
        Button(action: start) {
            Label("Start", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.green)
        .disabled(!canStart)
    }
}

/// Reps and weight side by side: tap one, then turn the Digital Crown or press − and +.
struct WatchInputsEditor: View {
    private enum Field: Hashable { case reps, weight }

    let edit: WatchInputsEdit
    let units: UnitSystem
    /// The rest left, kept in view while changing the next set.
    let restLeft: (Date) -> TimeInterval?
    /// A set that was done can have no reps.
    let fewestReps: Int
    @Binding var inputs: SetInputs
    @Environment(\.dismiss) private var dismiss
    @State private var field: Field
    /// Steps turned since `base`, so a weight like 42 isn't rounded just by opening this.
    @State private var turned = 0.0
    @State private var base: Double
    @FocusState private var crownFocused: Bool

    init(edit: WatchInputsEdit, units: UnitSystem, fewestReps: Int, inputs: Binding<SetInputs>,
         restLeft: @escaping (Date) -> TimeInterval?) {
        self.edit = edit
        self.units = units
        self.fewestReps = fewestReps
        self.restLeft = restLeft
        _inputs = inputs
        let values = inputs.wrappedValue
        // The weight is what most often has to change.
        _field = State(initialValue: values.weight == nil ? .reps : .weight)
        _base = State(initialValue: values.weight ?? Double(values.reps ?? 0))
    }

    private var step: Double { field == .weight ? units.weightIncrement : 1 }
    private var range: ClosedRange<Double> {
        field == .weight ? SetInputs.weightRange : Double(fewestReps)...Double(SetInputs.repRange.upperBound)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text(edit.name).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    if let number = edit.setNumber {
                        Text("Set \(number)").font(.footnote).foregroundStyle(.secondary)
                    }
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        if let left = restLeft(context.date) {
                            Label(WatchWorkoutView.clock(left), systemImage: "timer")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(left <= 10 ? Color.orange : Color.green)
                                .accessibilityLabel(Text("Rest left"))
                                .accessibilityValue(Text(verbatim: WatchWorkoutView.clock(left)))
                        }
                    }
                }
                HStack(spacing: 6) {
                    if let reps = inputs.reps { tile(.reps, value: "\(reps)", unit: Text("reps")) }
                    if let weight = inputs.weight {
                        tile(.weight, value: SetInputs.number(weight), unit: Text(verbatim: units.weightUnit))
                    }
                }
                HStack(spacing: 6) {
                    Button { nudge(-1) } label: { Image(systemName: "minus").frame(maxWidth: .infinity) }
                        .accessibilityLabel(Text("Less"))
                    Button { nudge(1) } label: { Image(systemName: "plus").frame(maxWidth: .infinity) }
                        .accessibilityLabel(Text("More"))
                }
                .buttonStyle(.bordered)
                .font(.title3)
            }
            .focusable()
            .focused($crownFocused)
            .digitalCrownRotation($turned, from: -2000, through: 2000, by: 1, sensitivity: .low,
                                  isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: turned) { _, steps in
                guard steps != 0 else { return }
                change(to: base + steps.rounded() * step)
            }
            .onAppear { crownFocused = true }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func tile(_ which: Field, value: String, unit: Text) -> some View {
        Button {
            field = which
            rebase()
            crownFocused = true
        } label: {
            VStack(spacing: 0) {
                Text(verbatim: value)
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                unit.font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(field == which ? Color.green : Color.gray.opacity(0.4),
                                                               lineWidth: field == which ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(which == .reps ? Text("Reps") : Text("Weight"))
        .accessibilityValue(which == .reps ? Text(verbatim: value) : Text(verbatim: "\(value) \(units.weightUnit)"))
        .accessibilityAdjustableAction { direction in
            field = which
            rebase()
            nudge(direction == .increment ? 1 : -1)
        }
    }

    private var current: Double { field == .weight ? inputs.weight ?? 0 : Double(inputs.reps ?? 0) }

    private func rebase() {
        base = current
        turned = 0
    }

    private func nudge(_ steps: Double) {
        change(to: current + steps * step)
        rebase()
    }

    private func change(to wanted: Double) {
        let value = min(max(wanted, range.lowerBound), range.upperBound)
        if value != current {
            if field == .weight { inputs.weight = value } else { inputs.reps = Int(value) }
        }
        // At the end of the range the crown turns back right away.
        if value != wanted {
            base = value
            turned = 0
        }
    }
}
