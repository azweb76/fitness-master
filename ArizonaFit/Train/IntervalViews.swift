import SwiftUI

/// Build an EMOM, AMRAP or Tabata: the time, the exercises and their reps, then start.
struct IntervalBuilderView: View {
    let format: IntervalSpec.Format

    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @State private var minutes: Int
    @State private var rounds = 8
    @State private var workSeconds = 20
    @State private var restSeconds = 10
    @State private var moves: [IntervalMove]
    @State private var addingExercise = false
    @State private var openedExercise: Exercise?

    private let library = ExerciseLibrary.bundled

    init(format: IntervalSpec.Format) {
        self.format = format
        switch format {
        case .emom:
            _minutes = State(initialValue: 10)
            _moves = State(initialValue: [IntervalMove(ExerciseLibrary.ID.pushUp, reps: 8),
                                          IntervalMove(ExerciseLibrary.ID.airSquat, reps: 12)])
        case .amrap:
            _minutes = State(initialValue: 12)
            _moves = State(initialValue: [IntervalMove(ExerciseLibrary.ID.airSquat, reps: 15),
                                          IntervalMove(ExerciseLibrary.ID.pushUp, reps: 10),
                                          IntervalMove(ExerciseLibrary.ID.plank, seconds: 30)])
        case .tabata:
            _minutes = State(initialValue: 4)
            _moves = State(initialValue: [IntervalMove("high-knees"), IntervalMove("mountain-climbers")])
        }
    }

    private var plan: WorkoutPlan {
        switch format {
        case .emom: return IntervalWorkouts.emom(moves, minutes: minutes)
        case .amrap: return IntervalWorkouts.amrap(moves, minutes: minutes)
        case .tabata: return IntervalWorkouts.tabata(moves.map(\.exerciseID), rounds: rounds, work: workSeconds, rest: restSeconds)
        }
    }

    var body: some View {
        Form {
            Section {
                Text(LocalizedStringKey(explanation))
                    .foregroundStyle(.secondary)
            }

            Section("Time") {
                switch format {
                case .emom, .amrap:
                    Stepper(value: $minutes, in: IntervalWorkouts.minuteRange) {
                        LabeledContent("Minutes", value: "\(minutes)")
                    }
                case .tabata:
                    Stepper(value: $rounds, in: IntervalWorkouts.tabataRoundRange) {
                        LabeledContent("Rounds", value: "\(rounds)")
                    }
                    Stepper(value: $workSeconds, in: 10...60, step: 5) {
                        LabeledContent("Work", value: "\(workSeconds) s")
                    }
                    Stepper(value: $restSeconds, in: 5...60, step: 5) {
                        LabeledContent("Rest", value: "\(restSeconds) s")
                    }
                    LabeledContent("Total", value: "\(Int((WorkoutEstimate.seconds(for: plan) / 60).rounded())) min")
                }
            }

            Section {
                ForEach($moves) { $move in
                    moveRow($move)
                }
                .onDelete { moves.remove(atOffsets: $0) }
                .onMove { moves.move(fromOffsets: $0, toOffset: $1) }
                Button("Add exercise", systemImage: "plus") { addingExercise = true }
            } header: {
                Text("Exercises")
            } footer: {
                Text(LocalizedStringKey(exercisesFooter))
            }
        }
        .navigationDestination(item: $openedExercise) { EditableExerciseView(exercise: $0) }
        .navigationTitle(format.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .safeAreaInset(edge: .bottom) {
            Button {
                app.start(quick: plan)
            } label: {
                Text("Start").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(moves.isEmpty)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
        .sheet(isPresented: $addingExercise) {
            ExercisePicker { item in
                switch item.goal {
                case .reps(let reps): moves.append(IntervalMove(item.exerciseID, reps: reps))
                case .seconds(let seconds): moves.append(IntervalMove(item.exerciseID, seconds: min(seconds, 60)))
                }
            }
        }
    }

    @ViewBuilder
    private func moveRow(_ move: Binding<IntervalMove>) -> some View {
        let exercise = library.exercise(id: move.wrappedValue.exerciseID)
        if format == .tabata {
            openButton(exercise) {
                Label(exercise?.name ?? move.wrappedValue.exerciseID, systemImage: exercise?.symbol ?? "figure.mixed.cardio")
            }
        } else if move.wrappedValue.reps != nil {
            Stepper(value: Binding(get: { move.wrappedValue.reps ?? 10 }, set: { move.wrappedValue.reps = $0 }),
                    in: CustomItem.repRange) {
                openButton(exercise) {
                    LabeledContent(exercise?.name ?? move.wrappedValue.exerciseID,
                                   value: Plural.count(move.wrappedValue.reps ?? 10, "rep"))
                }
            }
        } else {
            Stepper(value: Binding(get: { move.wrappedValue.seconds ?? 30 }, set: { move.wrappedValue.seconds = $0 }),
                    in: 5...60, step: 5) {
                openButton(exercise) {
                    LabeledContent(exercise?.name ?? move.wrappedValue.exerciseID,
                                   value: "\(move.wrappedValue.seconds ?? 30) s")
                }
            }
        }
    }

    /// A button, not a link: a link would take over the whole row, including the stepper.
    private func openButton<Content: View>(_ exercise: Exercise?, @ViewBuilder label: () -> Content) -> some View {
        Button { openedExercise = exercise } label: {
            label().frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit exercise")
    }

    private var explanation: String {
        switch format {
        case .emom:
            return "At the start of every minute, do the reps, then rest for what's left of the minute. If the reps take the whole minute, go straight into the next one."
        case .amrap:
            return "Go round the exercises back to back, with no set rests, for as many rounds as you can before the time runs out. Rest when you need to; the clock keeps going."
        case .tabata:
            return "Go all out while the clock runs, then rest for the short break. Classic Tabata is 8 rounds of 20 seconds on and 10 off: 4 minutes."
        }
    }

    private var exercisesFooter: String {
        switch format {
        case .emom: return "With several exercises, they take turns: one each minute."
        case .amrap: return "One round is every exercise once, in this order."
        case .tabata: return "With several exercises, they take turns: one each round."
        }
    }
}
