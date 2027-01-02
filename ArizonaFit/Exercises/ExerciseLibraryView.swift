import SwiftUI

/// Browse exercises available at the default workout location, grouped by equipment or type, or by role for one muscle.
struct ExerciseLibraryView: View {
    let library: ExerciseLibrary
    @EnvironmentObject private var training: TrainingStore

    enum Grouping: String, CaseIterable, Identifiable {
        case equipment = "Equipment", type = "Type"
        var id: String { rawValue }
    }

    @AppStorage("exerciseGrouping") private var grouping: Grouping = .equipment
    @State private var search = ""
    @State private var muscle: Muscle?

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let available = library.available(with: training.profile.equipment)
        let availableIDs = Set(available.map(\.id))
        List {
            Section {
                if query.isEmpty {
                    NavigationLink {
                        EquipmentSettingsView()
                    } label: {
                        LabeledContent("Equipment location", value: training.profile.defaultEquipmentLocation.displayName)
                    }
                }
                Picker("Muscle", selection: $muscle) {
                    Text("Any muscle").tag(nil as Muscle?)
                    ForEach(Muscle.allCases) { Text(LocalizedStringKey($0.title)).tag(Optional($0)) }
                }
                .accessibilityIdentifier("exerciseLibrary.muscle")
                if query.isEmpty, muscle == nil {
                    Picker("Group by", selection: $grouping) {
                        ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            if query.isEmpty, muscle == nil {
                switch grouping {
                case .equipment:
                    ForEach(library.groupedByEquipment(), id: \.group) { group in
                        let items = group.exercises.filter { availableIDs.contains($0.id) }
                        if !items.isEmpty {
                            Section {
                                ForEach(items) { row($0) }
                            } header: {
                                Label(group.group.title, systemImage: group.group.symbol)
                            }
                        }
                    }
                case .type:
                    ForEach(ExerciseKind.allCases, id: \.self) { kind in
                        let items = available.filter { $0.kind == kind }.sorted { $0.name < $1.name }
                        if !items.isEmpty {
                            Section(kind.title) { ForEach(items) { row($0) } }
                        }
                    }
                }
            } else {
                let results = ExerciseFilter(search: query, muscle: muscle, myEquipmentOnly: true)
                    .results(in: library, equipment: training.profile.equipment)
                if results.isEmpty {
                    if query.isEmpty {
                        ContentUnavailableView("No matching exercises", systemImage: "magnifyingglass")
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                } else if query.isEmpty, let muscle {
                    MuscleRoleSections(exercises: results, muscle: muscle) { row($0) }
                } else {
                    ForEach(results) { row($0) }
                }
            }

        }
        .listStyle(.insetGrouped)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Exercise, equipment, or muscle")
        .navigationTitle("Exercises")
    }

    // Destination link, like the rest of the app: a value link here (pushed by a
    // view-destination link) reset the stack and showed this list again.
    private func row(_ exercise: Exercise) -> some View {
        NavigationLink {
            EditableExerciseView(exercise: exercise, showsWorkoutCreation: true)
        } label: {
            ExerciseRow(exercise: exercise)
                .labeledForMovement(training.profile.movementFlags(forExercise: exercise.id))
        }
    }
}

/// Exercises for one muscle: those that mainly work it, then those where it helps.
struct MuscleRoleSections<Row: View>: View {
    let exercises: [Exercise]
    let muscle: Muscle
    @ViewBuilder let row: (Exercise) -> Row

    var body: some View {
        let roles = ExerciseFilter.byRole(exercises, for: muscle)
        if !roles.main.isEmpty {
            Section("Main muscle") { ForEach(roles.main) { row($0) } }
        }
        if !roles.supporting.isEmpty {
            Section("Supporting muscle") { ForEach(roles.supporting) { row($0) } }
        }
    }
}

struct ExerciseRow: View {
    let exercise: Exercise

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(exercise.name)
                Text(exercise.subtitle)
                    .font(DesignTokens.TypeStyle.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: exercise.symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(DesignTokens.accent)
        }
    }
}

/// An exercise opened to edit: its default reps and weight, its replacements and the weight finder, with the form
/// notes below. Every exercise shown in a list opens this, unless it belongs to a workout being edited.
struct EditableExerciseView: View {
    @EnvironmentObject private var training: TrainingStore
    let exercise: Exercise
    /// Off during a workout, where a test set would get in the way.
    var showsWeightFinder = true
    var showsWorkoutCreation = false

    var body: some View {
        ExerciseDetailView(exercise: exercise, showsWeightFinder: showsWeightFinder, showsReplacementSettings: true,
                           ownedEquipment: training.profile.equipment, showsWorkoutCreation: showsWorkoutCreation)
    }
}

struct ExerciseDetailView: View {
    let exercise: Exercise
    var showsWeightFinder = false
    var showsReplacementSettings = false
    var ownedEquipment: Set<Equipment> = []
    var showsWorkoutCreation = false

    var body: some View {
        let demonstration = ExerciseDemonstration.demo(for: exercise.id)
        let guide = FormGuides.guide(for: exercise.id)
        let breathing = guide?.breathing ?? demonstration?.breathing
        List {
            ExerciseSwapSection(exercise: exercise)
            if showsWorkoutCreation { ExerciseWorkoutCreationLink(exercise: exercise) }
            if showsReplacementSettings { ExerciseWorkoutDefaultsSection(exercise: exercise) }
            if let demonstration {
                Section("Demonstration") {
                    ExerciseDemonstrationView(demonstration: demonstration)
                }
            }
            Section("Exercise details") {
                let machine = RogueEchoMachine.required(for: exercise.id, equipment: ownedEquipment)
                LabeledContent("Equipment", value: machine?.equipment.displayName ?? exercise.equipmentDescription)
                LabeledContent("Tracked by") {
                    Text(exercise.metric == .reps ? "Reps" : "Time")
                }
                if let works = guide?.works {
                    LabeledContent("Target muscles", value: works)
                }
            }
            ExerciseAlternatesSection(exercise: exercise, showsWeightFinder: showsWeightFinder)
            if showsReplacementSettings {
                ExerciseReplacementSettings(exercise: exercise)
            }
            if showsWeightFinder, exercise.isWeighted {
                Section("Strength score") {
                    ExerciseStrengthRecordRows(exerciseID: exercise.id, expandChart: true)
                }
                Section {
                    NavigationLink {
                        WeightFinderView(exercise: exercise)
                    } label: {
                        Label("Find my weight", systemImage: "scalemass")
                    }
                } footer: {
                    Text("A few test sets work out the right training weight for you.")
                }
            }
            Section("Setup and movement") {
                ForEach(Array(exercise.cues.enumerated()), id: \.offset) { index, cue in
                    Label(cue, systemImage: "\(index + 1).circle")
                }
            }
            if let breathing {
                Section("Breathing") {
                    Label(breathing, systemImage: "wind")
                }
            }
            if let guide {
                if !guide.helps.isEmpty {
                    Section("How it helps") {
                        Text(guide.helps)
                    }
                }
                Section("Common mistakes") {
                    ForEach(guide.mistakes, id: \.self) { mistake in
                        Label(mistake, systemImage: "exclamationmark.triangle")
                            .symbolRenderingMode(.multicolor)
                    }
                }
                if guide.easier != nil || guide.harder != nil {
                    Section("Variations") {
                        if let easier = guide.easier { LabeledContent("Easier", value: easier) }
                        if let harder = guide.harder { LabeledContent("Harder", value: harder) }
                    }
                }
            }
            if exercise.defaultRestSeconds > 0 {
                Section {
                    LabeledContent("Default rest", value: "\(exercise.defaultRestSeconds) s")
                }
            }
            if let url = FormGuides.demoSearchURL(for: exercise) {
                Section {
                    Link(destination: url) {
                        Label("Search for form videos", systemImage: "arrow.up.right.square")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ExerciseWorkoutCreationLink: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    let exercise: Exercise

    var body: some View {
        let profile = training.profile
        let location = profile.defaultEquipmentLocation
        Section {
            NavigationLink {
                ExerciseSetupView(exercise: exercise, initialItem: startingItem(profile: profile),
                                  action: .previewWorkout) { configured in
                    app.start(oneOff: configured, at: location.id)
                }
            } label: {
                Label("Create workout", systemImage: "plus.circle")
            }
            .disabled(!exercise.isAvailable(with: location.equipment))
        }
    }

    private func startingItem(profile: TrainingProfile) -> CustomItem {
        let defaults = profile.exerciseTargetDefaults[exercise.id]
        let weight = defaults?.weight(in: profile.units) ?? profile.workingWeights[exercise.id]
        let lastWeight = training.log.lastSets(of: exercise.id).compactMap { $0.result?.weight }.max()
        var item = ExerciseFilter.startingItem(for: exercise, workingWeight: weight, lastWeight: lastWeight)
        if exercise.metric == .reps, let reps = defaults?.reps { item.goal = .reps(reps) }
        return item.clamped
    }
}

private struct ExerciseWorkoutDefaultsSection: View {
    @EnvironmentObject private var training: TrainingStore
    let exercise: Exercise

    var body: some View {
        let defaults = training.profile.exerciseTargetDefaults[exercise.id]
        let units = training.profile.units
        let machine = WattTarget.machine(for: exercise.id)
        if exercise.metric == .reps || exercise.isWeighted || machine != nil {
            Section {
                if exercise.metric == .reps {
                    let value = defaults?.reps.map { $0.formatted() } ?? String(localized: "Set by workout")
                    Stepper {
                        LabeledContent("Reps", value: value)
                    } onIncrement: {
                        changeReps(by: 1)
                    } onDecrement: {
                        changeReps(by: -1)
                    }
                }
                if exercise.isWeighted {
                    let value = defaults?.weight(in: units).map { "\(WeightFinder.number($0)) \(units.weightUnit)" }
                        ?? String(localized: "Set by workout")
                    Stepper {
                        LabeledContent("Weight", value: value)
                    } onIncrement: {
                        changeWeight(by: units.weightIncrement)
                    } onDecrement: {
                        changeWeight(by: -units.weightIncrement)
                    }
                }
                if let machine {
                    // Read fresh, not from `defaults`: a field checks what was saved right after an edit.
                    WattTargetFields(target: Binding(get: { training.profile.exerciseTargetDefaults[exercise.id]?.wattTarget }, set: { target in
                        training.updateProfile { profile in
                            var saved = profile.exerciseTargetDefaults[exercise.id] ?? ExerciseTargetDefaults()
                            saved.wattTarget = target
                            profile.exerciseTargetDefaults[exercise.id] = saved == ExerciseTargetDefaults() ? nil : saved
                        }
                    }), machine: machine)
                }
                if defaults != nil {
                    Button("Clear workout defaults") {
                        training.updateProfile { $0.exerciseTargetDefaults[exercise.id] = nil }
                    }
                }
            } header: {
                Text("Workout defaults")
            } footer: {
                Text("Applies to workouts you open from now on. A target saved for a specific set takes priority.")
            }
        }
    }

    private func changeReps(by step: Int) {
        let starting = ExerciseFilter.startingItem(for: exercise, workingWeight: nil, lastWeight: nil).target.prescribedReps
        training.updateProfile { profile in
            var saved = profile.exerciseTargetDefaults[exercise.id] ?? ExerciseTargetDefaults()
            saved.stepReps(by: step, startingAt: starting ?? 10)
            profile.exerciseTargetDefaults[exercise.id] = saved
        }
    }

    private func changeWeight(by step: Double) {
        let last = training.log.lastSets(of: exercise.id).compactMap { $0.result?.weight }.max()
        training.updateProfile { profile in
            var saved = profile.exerciseTargetDefaults[exercise.id] ?? ExerciseTargetDefaults()
            saved.stepWeight(by: step, startingAt: profile.workingWeights[exercise.id] ?? last ?? profile.units.fallbackWeight,
                             in: profile.units)
            profile.exerciseTargetDefaults[exercise.id] = saved
        }
    }
}

private struct ExerciseReplacementSettings: View {
    @EnvironmentObject private var training: TrainingStore
    let exercise: Exercise

    var body: some View {
        let location = training.profile.defaultEquipmentLocation
        let choicesByMode = Dictionary(uniqueKeysWithValues: ExerciseReplacementMode.allCases.map { mode in
            (mode, mode.candidates(for: exercise, equipment: location.equipment))
        })
        let modes = ExerciseReplacementMode.allCases.filter { mode in
            choicesByMode[mode]?.isEmpty == false || mode.selection(for: exercise.id, in: training.profile) != nil
        }
        let selectedEquipment = modes.compactMap { mode in
            mode.selection(for: exercise.id, in: training.profile).flatMap { ExerciseLibrary.bundled.exercise(id: $0) }
        }.flatMap(\.equipment)
        let missingEquipment = Equipment.missing(Set(selectedEquipment), from: location.equipment)
        if !modes.isEmpty {
            Section {
                ForEach(modes, id: \.self) { mode in
                    let choices = choicesByMode[mode] ?? []
                    let saved = mode.selection(for: exercise.id, in: training.profile)
                    Picker(selection: Binding(
                        get: { saved },
                        set: { choice in
                            training.updateProfile { mode.save(choice, for: exercise.id, in: &$0) }
                        }
                    )) {
                        Text("Automatic").tag(nil as String?)
                        if let saved, !choices.contains(where: { $0.id == saved }) {
                            Text("Unavailable replacement").tag(Optional(saved)).disabled(true)
                        }
                        ForEach(choices) { choice in
                            Text(choice.name).tag(Optional(choice.id))
                        }
                    } label: {
                        Text(mode.title)
                    }
                }
                if !missingEquipment.isEmpty {
                    let names = missingEquipment.map(\.displayName).sorted().formatted(.list(type: .and))
                    LabeledContent("Missing at \(location.displayName)", value: names)
                    Button("Add missing equipment to \(location.displayName)") {
                        training.updateProfile { profile in
                            guard let current = profile.equipmentLocation(location.id) else { return }
                            profile.setEquipment(current.equipment.union(missingEquipment), at: current.id)
                        }
                    }
                }
            } header: {
                Text("Exercise replacements")
            } footer: {
                Text("Choices use the equipment available at \(location.displayName). Your saved replacement applies when its setting is on and the equipment is available at your workout location.")
            }
        }
    }
}

extension ExerciseKind {
    var title: String {
        switch self {
        case .strength: return "Strength"
        case .cardio: return "Cardio"
        case .mobility: return "Mobility"
        }
    }
}

extension Exercise {
    var equipmentDescription: String {
        isBodyweight ? "Bodyweight" : equipment.map(\.displayName).sorted().joined(separator: ", ")
    }

    var subtitle: String {
        let measure = metric == .reps ? "Reps" : "Timed"
        return "\(equipmentDescription) · \(measure)"
    }
}
