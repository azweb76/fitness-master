import SwiftUI

struct WorkoutBrowserView: View {
    @EnvironmentObject private var training: TrainingStore
    @AppStorage("hiitClassMinutes") private var classMinutes = 45
    @AppStorage("zoneTwoMinutes") private var zoneTwoMinutes = 45
    @State private var query = ""
    @State private var filter = WorkoutCatalogFilter()
    @State private var showingFilters = false
    @State private var surprise: WorkoutCatalogID?
    @State private var noMatch = false

    init(category: WorkoutCatalogEntry.Category? = nil) {
        _filter = State(initialValue: WorkoutCatalogFilter(category: category))
    }

    var body: some View {
        let catalog = WorkoutCatalog(data: training.data, classMinutes: classMinutes, zoneTwoMinutes: zoneTwoMinutes)
        List {
            Section {
                Menu {
                    ForEach([5, 10, 15, 20, 30, 45], id: \.self) { minutes in
                        Button("Up to \(minutes) min") {
                            let candidates = catalog.surpriseCandidates(within: minutes,
                                                                        lowImpactOnly: training.profile.lowImpact,
                                                                        query: query, filter: filter)
                            surprise = candidates.randomElement()?.id
                            noMatch = surprise == nil
                        }
                    }
                } label: {
                    Label("Surprise me", systemImage: "shuffle")
                }
            }
            WorkoutSearchResults(entries: catalog.results(query: query, filter: filter))
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Browse workouts")
        .searchable(text: $query, prompt: "Workout or exercise")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                WorkoutFilterButton(active: filter != WorkoutCatalogFilter()) { showingFilters = true }
            }
        }
        .sheet(isPresented: $showingFilters) { WorkoutFilterEditor(filter: $filter) }
        .navigationDestination(item: $surprise) { id in
            if let entry = catalog.entries.first(where: { $0.id == id }) {
                WorkoutCatalogDetail(entry: entry)
            }
        }
        .alert("No workout fits that time", isPresented: $noMatch) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try more time or change the filters. Suggestions respect your equipment, sore spots, and low-impact preference.")
        }
    }
}

struct WorkoutSearchResults: View {
    let entries: [WorkoutCatalogEntry]

    var body: some View {
        if entries.isEmpty {
            ContentUnavailableView("No workouts found", systemImage: "magnifyingglass",
                                   description: Text("Try a different search or change the filters."))
        } else {
            ForEach(WorkoutCatalogEntry.Category.allCases) { category in
                let group = entries.filter { $0.category == category }
                if !group.isEmpty {
                    Section(category.title) {
                        ForEach(group) { WorkoutCatalogLink(entry: $0) }
                    }
                }
            }
        }
    }
}

struct WorkoutCatalogLink: View {
    @EnvironmentObject private var training: TrainingStore
    let entry: WorkoutCatalogEntry

    var body: some View {
        NavigationLink {
            WorkoutCatalogDetail(entry: entry)
        } label: {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text(entry.title)
                        if entry.requirements.fitsEquipment {
                            Text("\(entry.minutes) min · \(entry.category.title)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Needs equipment").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: entry.category.symbol).foregroundStyle(DesignTokens.accent)
                }
                Spacer()
                if training.data.favoriteWorkoutIDs.contains(entry.id) {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.accent)
                        .accessibilityLabel("Favorite")
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if entry.id.canFavorite {
                let favorite = training.data.favoriteWorkoutIDs.contains(entry.id)
                Button(favorite ? "Remove favorite" : "Add favorite", systemImage: favorite ? "star.slash" : "star") {
                    training.setWorkoutFavorite(entry.id, isFavorite: !favorite)
                }
                .tint(DesignTokens.accent)
            }
        }
    }
}

struct WorkoutCatalogDetail: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    let entry: WorkoutCatalogEntry

    var body: some View {
        if let id = entry.id.customID, let workout = training.data.customWorkouts.first(where: { $0.id == id }) {
            CustomWorkoutDetailView(workout: workout)
        } else {
            SessionDetailView(plan: entry.preparedPlan, isDone: false,
                              isPartial: entry.session.map { training.log.programStatus(for: $0.id) == .partial && $0.kind != .benchmark } ?? false,
                              canStart: entry.session?.kind != .benchmark || entry.requirements.fitsEquipment) {
                app.startDiscoveredWorkout(entry)
            }
            .toolbar {
                if entry.id.canFavorite {
                    ToolbarItem(placement: .primaryAction) { WorkoutFavoriteButton(id: entry.id) }
                }
            }
        }
    }
}

struct WorkoutFavoriteButton: View {
    @EnvironmentObject private var training: TrainingStore
    let id: WorkoutCatalogID

    var body: some View {
        let favorite = training.data.favoriteWorkoutIDs.contains(id)
        Button(favorite ? "Remove favorite" : "Add favorite", systemImage: favorite ? "star.fill" : "star") {
            training.setWorkoutFavorite(id, isFavorite: !favorite)
        }
        .labelStyle(.iconOnly)
    }
}

struct WorkoutFilterButton: View {
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(active ? "Filters applied" : "Filter workouts",
               systemImage: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
               action: action)
            .labelStyle(.iconOnly)
    }
}

struct WorkoutFilterEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var training: TrainingStore
    @Binding var filter: WorkoutCatalogFilter

    var body: some View {
        NavigationStack {
            Form {
                Picker("Maximum duration", selection: $filter.duration) {
                    Text("Any duration").tag(nil as Int?)
                    ForEach([5, 10, 15, 20, 30, 45, 60], id: \.self) { minutes in
                        Text("\(minutes) min").tag(minutes as Int?)
                    }
                }
                Picker("Workout type", selection: $filter.category) {
                    Text("Any type").tag(nil as WorkoutCatalogEntry.Category?)
                    ForEach(WorkoutCatalogEntry.Category.allCases) { category in
                        Text(category.title).tag(category as WorkoutCatalogEntry.Category?)
                    }
                }
                Picker("Equipment", selection: $filter.gear) {
                    Text("Any equipment").tag(nil as WorkoutCatalogFilter.Gear?)
                    Text("No equipment").tag(WorkoutCatalogFilter.Gear.bodyweight as WorkoutCatalogFilter.Gear?)
                    ForEach(Equipment.allCases.filter { Equipment.expanding(training.profile.equipment).contains($0) }, id: \.self) { item in
                        Text(LocalizedStringKey(item.displayName)).tag(WorkoutCatalogFilter.Gear.requires(item) as WorkoutCatalogFilter.Gear?)
                    }
                }
                Picker("Muscle", selection: $filter.muscle) {
                    Text("Any muscle").tag(nil as Muscle?)
                    ForEach(Muscle.allCases, id: \.self) { muscle in
                        Text(LocalizedStringKey(muscle.title)).tag(muscle as Muscle?)
                    }
                }
                Picker("Location", selection: $filter.environment) {
                    Text("Any location").tag(nil as WorkoutCatalogFilter.Environment?)
                    Text("Indoors").tag(WorkoutCatalogFilter.Environment.indoors as WorkoutCatalogFilter.Environment?)
                    Text("Outdoors").tag(WorkoutCatalogFilter.Environment.outdoors as WorkoutCatalogFilter.Environment?)
                }
                Toggle("Low-impact workouts", isOn: $filter.lowImpact)
            }
            .navigationTitle("Filter workouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Reset filters") { filter = WorkoutCatalogFilter() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct WorkoutModesView: View {
    var body: some View {
        List {
            HIITClassSection()
            ZoneTwoSection()
            Section("Interval timers") {
                NavigationLink {
                    WorkoutBrowserView(category: .interval)
                } label: {
                    Label("Browse interval presets", systemImage: "timer")
                }
                ForEach(IntervalSpec.Format.allCases) { format in
                    NavigationLink {
                        IntervalBuilderView(format: format)
                    } label: {
                        Label("Build your own \(format.title)", systemImage: format.symbol)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Classes and timers")
    }
}
