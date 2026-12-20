import SwiftUI

struct TodayQuickActions: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var logging = false

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text("Quick actions")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: DesignTokens.spaceXS) {
                Button { app.startJustFive() } label: {
                    tile("5 minutes", symbol: "timer")
                }
                NavigationLink {
                    TodayWalkView()
                } label: {
                    tile("Short walk", symbol: "figure.walk")
                }
                Button { app.start(quick: QuickWorkouts.mobility, source: .builtIn(.mobility)) } label: {
                    tile("Mobility", symbol: "figure.cooldown")
                }
                Button { logging = true } label: {
                    tile("Log exercise", symbol: "plus.circle")
                }
            }
            .buttonStyle(.plain)
        }
        .fmCard()
        .sheet(isPresented: $logging) { TodayQuickLogView() }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: DesignTokens.spaceXS), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    private func tile(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label {
            Text(title)
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(DesignTokens.accent)
        }
        .padding(DesignTokens.spaceSM)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(DesignTokens.groupedBackground, in: RoundedRectangle(cornerRadius: DesignTokens.cornerRadius))
        .contentShape(Rectangle())
    }
}

private struct TodayWalkView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore

    private let plan = QuickWorkouts.shortWalk

    var body: some View {
        let eased = app.easedForSoreSpots(plan)
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Label("15-minute walk", systemImage: "figure.walk").font(.title2.bold())
                let isOutdoor = OutdoorCardio.isOutdoor(eased.plan)
                TodayWorkoutConditions(isOutdoor: isOutdoor, sorenessChanges: eased.changes.count)
                if isOutdoor {
                    Button("Walk indoors", systemImage: "house", action: startIndoors)
                        .buttonStyle(.bordered)
                }
                Button("Start walk") { app.start(quick: plan, source: .builtIn(.shortWalk)) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            .fmCard()
            .padding()
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(DesignTokens.groupedBackground)
        .navigationTitle("Short walk")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func startIndoors() {
        app.start(quick: OutdoorCardio.indoorPlan(plan, equipment: training.profile.equipment), source: .builtIn(.shortWalk))
    }
}

private struct TodayQuickLogView: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var exercise: Exercise?
    @State private var sets = 1
    @State private var reps: Int? = 10
    @State private var seconds: Int? = 60
    @State private var weight: Double?

    var body: some View {
        NavigationStack {
            Form {
                NavigationLink {
                    TodayLogExercisePicker(selection: $exercise)
                } label: {
                    LabeledContent {
                        if let exercise { Text(LocalizedStringKey(exercise.name)) }
                    } label: {
                        Text("Choose exercise")
                    }
                }
                if let exercise {
                    Section {
                        Stepper("Sets: \(sets.formatted())", value: $sets, in: 1...20)
                        if exercise.metric == .duration {
                            TextField("Seconds per set", value: $seconds, format: .number)
                                .keyboardType(.numberPad)
                        } else {
                            TextField("Reps per set", value: $reps, format: .number)
                                .keyboardType(.numberPad)
                        }
                        if exercise.isWeighted {
                            TextField("Weight (\(training.profile.units.weightUnit))", value: $weight, format: .number)
                                .keyboardType(.decimalPad)
                        }
                    } footer: {
                        Text("Adds the exercise to your workout history and daily goal.")
                    }
                }
            }
            .navigationTitle("Log exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave)
                }
            }
            .trainingSaveAlert(training)
        }
    }

    private var canSave: Bool {
        guard let exercise else { return false }
        if exercise.isWeighted, let weight, !weight.isFinite || weight < 0 { return false }
        if exercise.metric == .duration { return seconds.map { (1...7200).contains($0) } ?? false }
        return reps.map { (1...1000).contains($0) } ?? false
    }

    private func save() {
        guard canSave, let exercise else { return }
        let workout = QuickLog.workout(exercise: exercise, sets: sets,
                                       reps: exercise.metric == .reps ? reps : nil,
                                       seconds: exercise.metric == .duration ? seconds : nil,
                                       weight: exercise.isWeighted ? weight : nil, endingAt: Date())
        if training.record(workout) { dismiss() }
    }
}

private struct TodayLogExercisePicker: View {
    @Binding var selection: Exercise?
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var matches: [Exercise] {
        let exercises = ExerciseLibrary.bundled.exercises
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return exercises.filter {
            query.isEmpty || String(localized: String.LocalizationValue($0.name)).localizedStandardContains(query)
        }
        .sorted {
            let a = String(localized: String.LocalizationValue($0.name))
            let b = String(localized: String.LocalizationValue($1.name))
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }

    var body: some View {
        List(matches) { exercise in
            Button {
                selection = exercise
                dismiss()
            } label: {
                Label(LocalizedStringKey(exercise.name), systemImage: exercise.symbol)
            }
        }
        .overlay {
            if matches.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, prompt: "Exercise")
        .navigationTitle("Choose exercise")
        .navigationBarTitleDisplayMode(.inline)
    }
}
