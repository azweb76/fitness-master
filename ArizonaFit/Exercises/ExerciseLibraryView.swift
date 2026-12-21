import SwiftUI

/// Browse the bundled exercises, grouped by what you need (bodyweight, dumbbells, gym) or by type.
struct ExerciseLibraryView: View {
    let library: ExerciseLibrary

    enum Grouping: String, CaseIterable, Identifiable {
        case equipment = "Equipment", type = "Type"
        var id: String { rawValue }
    }

    @AppStorage("exerciseGrouping") private var grouping: Grouping = .equipment
    @State private var search = ""

    private func matches(_ exercises: [Exercise]) -> [Exercise] {
        search.isEmpty ? exercises : exercises.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            Section {
                Picker("Group by", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            switch grouping {
            case .equipment:
                ForEach(library.groupedByEquipment(), id: \.group) { group in
                    let items = matches(group.exercises)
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
                    let items = matches(library.exercises(kind: kind)).sorted { $0.name < $1.name }
                    if !items.isEmpty {
                        Section(kind.title) {
                            ForEach(items) { row($0) }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $search)
        .navigationTitle("Exercises")
    }

    // Destination link, like the rest of the app: a value link here (pushed by a
    // view-destination link) reset the stack and showed this list again.
    private func row(_ exercise: Exercise) -> some View {
        NavigationLink {
            ExerciseDetailView(exercise: exercise, showsWeightFinder: true)
        } label: {
            ExerciseRow(exercise: exercise)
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
