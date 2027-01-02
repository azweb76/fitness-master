import SwiftUI

/// Search and add or replace from the results. Exercise details are available separately.
struct ExercisePicker: View {
    let equipmentLocationID: String?
    let replacing: CustomItem?
    let replacingInSuperset: Bool
    private let initialMuscle: Muscle?
    let onAdd: (CustomItem) -> Void

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("favoriteExercises") private var favoritesRaw = ""
    @State private var filter: ExerciseFilter
    @State private var addedCount = 0
    @State private var lastAdded: String?
    @State private var showingDetails: Exercise?
    @FocusState private var searchFocused: Bool
    private let library = ExerciseLibrary.bundled

    init(equipmentLocationID: String? = nil, replacing: CustomItem? = nil, replacingInSuperset: Bool = false,
         initialMuscle: Muscle? = nil, onAdd: @escaping (CustomItem) -> Void) {
        self.equipmentLocationID = equipmentLocationID
        self.replacing = replacing
        self.replacingInSuperset = replacingInSuperset
        self.initialMuscle = initialMuscle
        self.onAdd = onAdd
        _filter = State(initialValue: ExerciseFilter(muscle: initialMuscle))
    }

    private var equipment: Set<Equipment> {
        guard let equipmentLocationID else { return training.profile.equipment }
        return training.profile.equipmentLocation(equipmentLocationID)?.equipment ?? []
    }
    private var favorites: Set<String> { Set(favoritesRaw.split(separator: ",").map(String.init)) }

    private var searchIsEmpty: Bool {
        filter.search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var matches: [Exercise] {
        var searchFilter = filter
        if equipmentLocationID != nil { searchFilter.myEquipmentOnly = true }
        return searchFilter.results(in: library, equipment: equipment).filter { $0.id != replacing?.exerciseID }
    }

    var body: some View {
        let matches = matches
        NavigationStack {
            List {
                Section {
                    filterBar
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                if matches.isEmpty {
                    if searchIsEmpty {
                        ContentUnavailableView("No matching exercises", systemImage: "magnifyingglass")
                    } else {
                        ContentUnavailableView.search(text: filter.search)
                    }
                } else if searchIsEmpty {
                    browse(matches)
                } else {
                    Section {
                        ForEach(matches) { row($0) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                searchBar
            }
            .navigationTitle(replacing == nil ? "Add exercise" : "Replace exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(addedCount == 0 ? "Cancel" : "Done") { dismiss() }
                }
            }
            .navigationDestination(item: $showingDetails) { exercise in
                ExerciseSetupView(exercise: exercise, initialItem: startingItem(exercise),
                                  action: replacing == nil ? .add : .replace, usesSupersetRounds: replacingInSuperset,
                                  isFavorite: favorites.contains(exercise.id), toggleFavorite: { toggleFavorite(exercise.id) },
                                  onSelectAlternate: { showingDetails = $0 }) { item in
                    add(item, name: exercise.name)
                }
                .id(exercise.id)
                .environment(\.exerciseLocationID, equipmentLocationID)
            }
            .safeAreaInset(edge: .bottom) {
                if let lastAdded {
                    Label("Added \(lastAdded)", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, DesignTokens.spaceMD)
                        .padding(.vertical, DesignTokens.spaceSM)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, DesignTokens.spaceSM)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .task { if initialMuscle == nil { searchFocused = true } }
        .task(id: addedCount) {
            guard addedCount > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation { lastAdded = nil }
        }
    }

    private var searchBar: some View {
        HStack(spacing: DesignTokens.spaceSM) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Exercise, equipment, or muscle", text: $filter.search)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
                .accessibilityIdentifier("exercisePicker.search")
            if !filter.search.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") {
                    filter.search = ""
                    searchFocused = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
            }
        }
        .padding(DesignTokens.spaceSM)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: DesignTokens.cornerRadius))
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.vertical, DesignTokens.spaceXS)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private func browse(_ matches: [Exercise]) -> some View {
        let available = matches.filter { $0.isAvailable(with: equipment) }
        let availableByID = Dictionary(uniqueKeysWithValues: available.map { ($0.id, $0) })
        let favoriteMatches = available.filter { favorites.contains($0.id) }
        let recentMatches = ExerciseFilter.recentIDs(in: training.data.workouts).compactMap { id in
            favorites.contains(id) ? nil : availableByID[id]
        }
        let featuredIDs = Set((favoriteMatches + recentMatches).map(\.id))
        if !favoriteMatches.isEmpty {
            Section("Favorites") { ForEach(favoriteMatches) { row($0) } }
        }
        if !recentMatches.isEmpty {
            Section("Recent") { ForEach(recentMatches) { row($0) } }
        }
        let others = available.filter { !featuredIDs.contains($0.id) }
        if let muscle = filter.muscle {
            MuscleRoleSections(exercises: others, muscle: muscle) { row($0) }
        } else {
            ForEach(EquipmentGroup.allCases, id: \.self) { group in
                let exercises = others.filter { EquipmentGroup($0) == group }
                if !exercises.isEmpty {
                    Section(group.title) { ForEach(exercises) { row($0) } }
                }
            }
        }
        let unavailable = matches.filter { !$0.isAvailable(with: equipment) }
        if !unavailable.isEmpty {
            Section("Needs other equipment") { ForEach(unavailable) { row($0) } }
        }
    }

    // MARK: Filters

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.spaceXS) {
                Menu {
                    Button("Any muscle") { filter.muscle = nil }
                    ForEach(Muscle.allCases, id: \.self) { muscle in
                        Button(LocalizedStringKey(muscle.title)) { filter.muscle = muscle }
                    }
                } label: {
                    chip(filter.muscle.map { LocalizedStringKey($0.title) } ?? "Muscle",
                         systemImage: "figure.arms.open", on: filter.muscle != nil)
                }
                Menu {
                    Button("Any type") { filter.kind = nil }
                    ForEach(ExerciseKind.allCases, id: \.self) { kind in
                        Button(LocalizedStringKey(kind.title)) { filter.kind = kind }
                    }
                } label: {
                    chip(filter.kind.map { LocalizedStringKey($0.title) } ?? "Type",
                         systemImage: "square.grid.2x2", on: filter.kind != nil)
                }
                if equipmentLocationID == nil {
                    Button {
                        filter.myEquipmentOnly.toggle()
                    } label: {
                        chip("My equipment", systemImage: "dumbbell", on: filter.myEquipmentOnly)
                    }
                }
                if filter.isActive {
                    Button {
                        filter.muscle = nil
                        filter.kind = nil
                        filter.myEquipmentOnly = false
                    } label: {
                        chip("Clear", systemImage: "xmark", on: false)
                    }
                }
            }
            .padding(.vertical, DesignTokens.spaceXXS)
        }
    }

    private func chip(_ title: LocalizedStringKey, systemImage: String, on: Bool) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, DesignTokens.spaceSM)
            .padding(.vertical, DesignTokens.spaceXS)
            .foregroundStyle(on ? Color.white : Color.primary)
            .background(on ? AnyShapeStyle(DesignTokens.accent) : AnyShapeStyle(.thinMaterial), in: Capsule())
    }

    // MARK: Rows

    private func row(_ exercise: Exercise) -> some View {
        let name = exercise.name
        return HStack(spacing: DesignTokens.spaceSM) {
            Button {
                add(startingItem(exercise), name: name)
            } label: {
                HStack {
                    ExerciseRow(exercise: exercise)
                        .labeledForMovement(training.profile.movementFlags(forExercise: exercise.id))
                    Spacer()
                    if favorites.contains(exercise.id) {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(DesignTokens.accent)
                    }
                    Image(systemName: replacing == nil ? "plus.circle.fill" : "arrow.left.arrow.right.circle.fill")
                        .foregroundStyle(DesignTokens.accent)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(replacing == nil ? Text("Add \(name)") : Text("Replace with \(name)"))
            Button("Details for \(name)", systemImage: "info.circle") {
                searchFocused = false
                showingDetails = exercise
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .frame(minWidth: 44, minHeight: 44)
        }
        .swipeActions(edge: .leading) {
            Button {
                toggleFavorite(exercise.id)
            } label: {
                Label(favorites.contains(exercise.id) ? "Unfavorite" : "Favorite", systemImage: "star")
            }
            .tint(.yellow)
        }
    }

    private func startingItem(_ exercise: Exercise) -> CustomItem {
        let starter = ExerciseFilter.startingItem(
            for: exercise,
            workingWeight: training.profile.workingWeights[exercise.id],
            lastWeight: training.log.lastSets(of: exercise.id).compactMap { $0.result?.weight }.max())
        return replacing?.replacingExercise(with: starter) ?? starter
    }

    private func add(_ item: CustomItem, name: String) {
        onAdd(item)
        if replacing != nil { return }
        addedCount += 1
        withAnimation { lastAdded = name }
    }

    private func toggleFavorite(_ id: String) {
        var set = favorites
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        favoritesRaw = set.sorted().joined(separator: ",")
    }
}

/// Preview an exercise and set it up before adding: sets, reps or time, weight (with the weight
/// finder), rest, and its form notes.
struct ExerciseSetupView: View {
    enum Action: Equatable {
        case add, replace, previewWorkout

        var title: LocalizedStringKey {
            switch self {
            case .add: "Add to workout"
            case .replace: "Replace exercise"
            case .previewWorkout: "Preview workout"
            }
        }
    }

    let exercise: Exercise
    let initialItem: CustomItem
    let action: Action
    var usesSupersetRounds = false
    var isFavorite = false
    var toggleFavorite: (() -> Void)?
    /// Sets up an alternate instead. Nil leaves the alternates out.
    var onSelectAlternate: ((Exercise) -> Void)?
    let onConfirm: (CustomItem) -> Void

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var item: CustomItem?
    @State private var favorite = false

    private var units: UnitSystem { training.profile.units }

    var body: some View {
        List {
            Section {
                HStack(spacing: DesignTokens.spaceSM) {
                    Image(systemName: exercise.symbol)
                        .font(.system(size: 40))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(DesignTokens.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text(exercise.subtitle).font(.subheadline).foregroundStyle(.secondary)
                        if let works = FormGuides.guide(for: exercise.id)?.works {
                            Text(works).font(.subheadline)
                        }
                    }
                }
            }

            if let binding = Binding($item) {
                Section("Set up") {
                    if !usesSupersetRounds {
                        Stepper("Sets: \(binding.wrappedValue.sets)", value: binding.sets, in: CustomItem.setRange)
                    }
                    switch binding.wrappedValue.goal {
                    case .reps(let reps):
                        Stepper("Reps: \(reps)", value: Binding(get: { reps }, set: { binding.wrappedValue.goal = .reps($0) }),
                                in: CustomItem.repRange)
                    case .seconds(let seconds):
                        ExerciseDurationEditor(duration: Binding(
                            get: { seconds }, set: { binding.wrappedValue.goal = .seconds($0) }
                        ))
                    }
                    if exercise.isWeighted {
                        Stepper("Weight: \(binding.wrappedValue.weight.map { WeightFinder.number($0) + " " + units.weightUnit } ?? "—")",
                                value: Binding(get: { binding.wrappedValue.weight ?? 0 },
                                               set: { binding.wrappedValue.weight = $0 > 0 ? $0 : nil }),
                                in: 0...1000, step: units.weightIncrement)
                        NavigationLink {
                            WeightFinderView(exercise: exercise)
                        } label: {
                            Label("Find my weight", systemImage: "scalemass")
                        }
                    }
                    if !usesSupersetRounds {
                        DurationPicker("Rest", seconds: binding.restSeconds, steps: .rest)
                    }
                }
            }

            if let binding = Binding($item) {
                CustomItemSetTargets(item: binding, exercise: exercise, units: units)
                if exercise.kind == .cardio { CustomItemEffortSection(item: binding, inSuperset: usesSupersetRounds) }
            }

            if let onSelectAlternate { ExerciseAlternatesSection(exercise: exercise, onSelect: onSelectAlternate) }

            if let demonstration = ExerciseDemonstration.demo(for: exercise.id) {
                Section("Demonstration") {
                    ExerciseDemonstrationView(demonstration: demonstration)
                }
            }

            Section("How to") {
                ForEach(Array(exercise.cues.enumerated()), id: \.offset) { index, cue in
                    Label(cue, systemImage: "\(index + 1).circle")
                }
            }
            if let guide = FormGuides.guide(for: exercise.id) {
                if !guide.helps.isEmpty {
                    Section("How it helps") { Text(guide.helps) }
                }
                Section("Common mistakes") {
                    ForEach(guide.mistakes, id: \.self) { mistake in
                        Label(mistake, systemImage: "exclamationmark.triangle")
                            .symbolRenderingMode(.multicolor)
                    }
                }
            }
            if let url = FormGuides.demoSearchURL(for: exercise) {
                Section {
                    Link(destination: url) {
                        Label("Watch a form video", systemImage: "play.rectangle.fill")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let toggleFavorite {
                    Button {
                        toggleFavorite()
                        favorite.toggle()
                    } label: {
                        Image(systemName: favorite ? "star.fill" : "star")
                    }
                    .accessibilityLabel(favorite ? "Unfavorite" : "Favorite")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                guard let item else { return }
                onConfirm(item.clamped)
                if action == .add { dismiss() }
            } label: {
                Text(action.title).font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
        .onAppear {
            favorite = isFavorite
            if item == nil { item = initialItem }
        }
        // A weight saved in the weight finder fills in here.
        .onChange(of: training.profile.workingWeights[exercise.id]) { _, found in
            if let found { item?.weight = found }
        }
    }
}
