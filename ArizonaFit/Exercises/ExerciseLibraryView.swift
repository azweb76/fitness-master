import SwiftUI

/// Browse exercises available at the default workout location, grouped by equipment or type.
struct ExerciseLibraryView: View {
    let library: ExerciseLibrary
    @EnvironmentObject private var training: TrainingStore

    enum Grouping: String, CaseIterable, Identifiable {
        case equipment = "Equipment", type = "Type"
        var id: String { rawValue }
    }

    @AppStorage("exerciseGrouping") private var grouping: Grouping = .equipment
    @State private var search = ""

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let available = library.available(with: training.profile.equipment)
        let availableIDs = Set(available.map(\.id))
        List {
            if query.isEmpty {
                Section {
                    NavigationLink {
                        EquipmentSettingsView()
                    } label: {
                        LabeledContent("Equipment location", value: training.profile.defaultEquipmentLocation.displayName)
                    }
                    Picker("Group by", selection: $grouping) {
                        ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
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
                let results = ExerciseFilter(search: query, myEquipmentOnly: true)
                    .results(in: library, equipment: training.profile.equipment)
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ForEach(results) { row($0) }
                }
            }

        }
        .listStyle(.insetGrouped)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Exercise or muscle")
        .navigationTitle("Exercises")
    }

    // Destination link, like the rest of the app: a value link here (pushed by a
    // view-destination link) reset the stack and showed this list again.
    private func row(_ exercise: Exercise) -> some View {
        NavigationLink {
            ExerciseDetailView(exercise: exercise, showsWeightFinder: true, showsReplacementSettings: true)
        } label: {
            ExerciseRow(exercise: exercise)
                .labeledForMovement(training.profile.movementFlags(forExercise: exercise.id))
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

struct ExerciseDetailView: View {
    let exercise: Exercise
    /// Off in sheets shown during a workout, which don't carry the training store.
    var showsWeightFinder = false
    var showsReplacementSettings = false

    var body: some View {
        let demonstration = ExerciseDemonstration.demo(for: exercise.id)
        let guide = FormGuides.guide(for: exercise.id)
        let breathing = guide?.breathing ?? demonstration?.breathing
        List {
            if let demonstration {
                Section("Demonstration") {
                    ExerciseDemonstrationView(demonstration: demonstration)
                }
            }
            Section("Exercise details") {
                LabeledContent("Equipment", value: exercise.equipmentDescription)
                LabeledContent("Tracked by") {
                    Text(exercise.metric == .reps ? "Reps" : "Time")
                }
                if let works = guide?.works {
                    LabeledContent("Target muscles", value: works)
                }
            }
            if showsReplacementSettings {
                ExerciseReplacementSettings(exercise: exercise)
            }
            if showsWeightFinder, exercise.isWeighted {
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
        let missingEquipment = Set(selectedEquipment).subtracting(location.equipment)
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
