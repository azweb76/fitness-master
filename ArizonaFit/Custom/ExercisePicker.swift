import SwiftUI

/// Add Exercise: search, filter by muscle / type / equipment, favourites and recents, a preview
/// with form notes, sets / reps / weight set inline, and the weight finder. Stays open so you
/// can add several exercises; Done closes it.
struct ExercisePicker: View {
    let onAdd: (CustomItem) -> Void

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("favoriteExercises") private var favoritesRaw = ""
    @State private var filter = ExerciseFilter()
    @State private var addedCount = 0
    @State private var lastAdded: String?
    private let library = ExerciseLibrary.bundled

    private var equipment: Set<Equipment> { training.profile.equipment }
    private var favorites: Set<String> { Set(favoritesRaw.split(separator: ",").map(String.init)) }

    private var matches: [Exercise] {
        library.exercises.filter { filter.matches($0, equipment: equipment) }
    }

    private var favoriteMatches: [Exercise] {
        matches.filter { favorites.contains($0.id) }.sorted { $0.name < $1.name }
    }

    private var recentMatches: [Exercise] {
        let ids = ExerciseFilter.recentIDs(in: training.data.workouts)
        let allowed = Set(matches.map(\.id))
        return ids.filter { allowed.contains($0) && !favorites.contains($0) }.compactMap { library.exercise(id: $0) }
    }

    private var unavailable: [Exercise] {
        matches.filter { !$0.isAvailable(with: equipment) }.sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    filterBar
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                if matches.isEmpty {
                    ContentUnavailableView.search(text: filter.search)
                }
                if !favoriteMatches.isEmpty {
                    Section("Favorites") { ForEach(favoriteMatches) { row($0) } }
                }
                if !recentMatches.isEmpty, filter.search.isEmpty {
                    Section("Recent") { ForEach(recentMatches) { row($0) } }
                }
                ForEach(EquipmentGroup.allCases, id: \.self) { group in
                    let items = matches.filter { EquipmentGroup($0) == group && $0.isAvailable(with: equipment) }
                        .sorted { $0.name < $1.name }
                    if !items.isEmpty {
                        Section(group.title) { ForEach(items) { row($0) } }
                    }
                }
                if !unavailable.isEmpty {
                    Section {
                        ForEach(unavailable) { row($0) }
                    } header: {
                        Text("Needs other equipment")
                    } footer: {
                        Text("Add equipment you own in Settings → Training.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $filter.search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text("Exercise or muscle"))
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(addedCount == 0 ? "Cancel" : "Done") { dismiss() }
                }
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
                Button {
                    filter.myEquipmentOnly.toggle()
                } label: {
                    chip("My equipment", systemImage: "dumbbell", on: filter.myEquipmentOnly)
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
        NavigationLink {
            AddExerciseDetail(exercise: exercise, isFavorite: favorites.contains(exercise.id),
                              toggleFavorite: { toggleFavorite(exercise.id) }) { item in
                add(item, name: exercise.name)
            }
        } label: {
            HStack {
                ExerciseRow(exercise: exercise)
                    .labeledForMovement(training.profile.movementFlags(forExercise: exercise.id))
                Spacer()
                if favorites.contains(exercise.id) {
                    Image(systemName: "star.fill").foregroundStyle(.yellow).accessibilityLabel("Favorite")
                }
                Button {
                    add(startingItem(exercise), name: exercise.name)
                } label: {
                    Image(systemName: "plus.circle.fill").font(.title3)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Add \(exercise.name)")
            }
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
        ExerciseFilter.startingItem(
            for: exercise,
            workingWeight: training.profile.workingWeights[exercise.id],
            lastWeight: training.log.lastSets(of: exercise.id).compactMap { $0.result?.weight }.max())
    }

    private func add(_ item: CustomItem, name: String) {
        onAdd(item)
        addedCount += 1
        withAnimation { lastAdded = name }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { if lastAdded == name { lastAdded = nil } }
        }
    }

    private func toggleFavorite(_ id: String) {
        var set = favorites
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        favoritesRaw = set.sorted().joined(separator: ",")
    }
}

/// Preview an exercise and set it up before adding: sets, reps or time, weight (with the weight
/// finder), rest, and its form notes.
private struct AddExerciseDetail: View {
    let exercise: Exercise
    let isFavorite: Bool
    let toggleFavorite: () -> Void
    let onAdd: (CustomItem) -> Void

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
                    Stepper("Sets: \(binding.wrappedValue.sets)", value: binding.sets, in: CustomItem.setRange)
                    switch binding.wrappedValue.goal {
                    case .reps(let reps):
                        Stepper("Reps: \(reps)", value: Binding(get: { reps }, set: { binding.wrappedValue.goal = .reps($0) }),
                                in: CustomItem.repRange)
                    case .seconds(let seconds):
                        Stepper("Time: \(ActiveWorkoutView.clock(TimeInterval(seconds)))",
                                value: Binding(get: { seconds }, set: { binding.wrappedValue.goal = .seconds($0) }),
                                in: CustomItem.secondsRange, step: seconds >= 120 ? 60 : 5)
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
                    Stepper("Rest: \(binding.wrappedValue.restSeconds) s", value: binding.restSeconds,
                            in: CustomItem.restRange, step: 15)
                }
            }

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
                Button {
                    toggleFavorite()
                    favorite.toggle()
                } label: {
                    Image(systemName: favorite ? "star.fill" : "star")
                }
                .accessibilityLabel(favorite ? "Unfavorite" : "Favorite")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                if let item { onAdd(item.clamped) }
                dismiss()
            } label: {
                Text("Add to workout").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
        .onAppear {
            favorite = isFavorite
            if item == nil {
                item = ExerciseFilter.startingItem(
                    for: exercise,
                    workingWeight: training.profile.workingWeights[exercise.id],
                    lastWeight: training.log.lastSets(of: exercise.id).compactMap { $0.result?.weight }.max())
            }
        }
        // A weight saved in the weight finder fills in here.
        .onChange(of: training.profile.workingWeights[exercise.id]) { _, found in
            if let found { item?.weight = found }
        }
    }
}
