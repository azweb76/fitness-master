import SwiftUI
import UniformTypeIdentifiers

struct TrainingHistoryView: View {
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        TrainingHistoryList()
            .id(training.generation)
    }
}

private struct TrainingHistoryList: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @State private var index: TrainingHistory?
    @State private var indexRevision = UUID()
    @State private var rows: [TrainingHistory.Row] = []
    @State private var filters = TrainingHistory.Filters()
    @State private var appliedFilters = TrainingHistory.Filters()
    @State private var selected: Set<UUID> = []
    @State private var choosingFilters = false
    @State private var showingComparison = false
    @State private var external: [ExternalWorkout]?
    @State private var healthError = false
    @State private var export: HistoryCSV?
    @State private var exporting = false
    @State private var exportError: String?
    @State private var pendingDeletion: ListDeletion<UUID>?

    private struct HistoryInput: Equatable {
        var generation: UUID
        var units: UnitSystem
        var workouts: [CompletedWorkout]
        var external: [ExternalWorkout]
    }

    private var input: HistoryInput {
        HistoryInput(generation: training.generation, units: training.profile.units, workouts: training.data.workouts,
                     external: training.allowsOwnerServices ? (external ?? health.externalWorkouts) : [])
    }

    var body: some View {
        let input = input
        List {
            if training.data.savedRoutes.values.contains(where: \.isFavorite) {
                NavigationLink {
                    FavoriteRoutesView()
                } label: {
                    Label("Favorite routes", systemImage: "star")
                }
            }
            if healthError {
                Text("Older Apple Health workouts couldn't be loaded. Pull to refresh to try again.")
                    .font(.footnote)
            }
            if index == nil {
                ProgressView("Loading workouts")
            } else if rows.isEmpty {
                ContentUnavailableView("No matching workouts", systemImage: "magnifyingglass")
            }
            ForEach(rows) { row in
                HStack {
                    NavigationLink {
                        detail(for: row.entry)
                    } label: {
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                            HistoryRow(entry: row.entry, units: training.profile.units)
                            if row.isRecord {
                                Label("Personal record", systemImage: "trophy")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        if selected.remove(row.id) == nil { selected.insert(row.id) }
                    } label: {
                        Image(systemName: selected.contains(row.id) ? "checkmark.circle.fill" : "circle")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .disabled(selected.count == 2 && !selected.contains(row.id))
                    .accessibilityLabel(selected.contains(row.id) ? Text("Remove \(row.title) from comparison") : Text("Select \(row.title) for comparison"))
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if case .app(let workout) = row.entry {
                        Button("Delete", role: .destructive) {
                            pendingDeletion = .init(item: workout.id, name: workout.title, generation: training.generation)
                        }
                    }
                }
            }
        }
        .confirmListDeletion($pendingDeletion, training: training,
                             message: "This workout and its Arizona Fit details will be removed from your training history.") { id in
            let generation = training.generation
            Task {
                guard generation == training.generation else { return }
                await training.deleteWorkoutInBackground(id: id)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !selected.isEmpty {
                HStack {
                    Text("\(selected.count) of 2 selected")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Button("Compare workouts") { showingComparison = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(selected.count != 2)
                }
                .padding(DesignTokens.spaceMD)
                .background(.regularMaterial)
            }
        }
        .navigationTitle("Training history")
        .searchable(text: $filters.query, prompt: "Workout or exercise")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Filters", systemImage: filters.hasFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
                    choosingFilters = true
                }
                .accessibilityIdentifier("history.filters")
                Button("Export matching workouts", systemImage: "square.and.arrow.up") { prepareExport() }
                    .disabled(rows.isEmpty || filters != appliedFilters)
            }
        }
        .sheet(isPresented: $choosingFilters) { filterSheet }
        .navigationDestination(isPresented: $showingComparison) {
            comparison
        }
        .fileExporter(isPresented: $exporting, document: export, contentType: .commaSeparatedText,
                      defaultFilename: "arizona-fit-training-history.csv") { result in
            if case .failure(let error) = result { exportError = error.localizedDescription }
            export = nil
        }
        .alert("Couldn't export training history", isPresented: Binding(
            get: { exportError != nil }, set: { if !$0 { exportError = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(exportError ?? "") }
        .task(id: input) {
            let snapshot = await Task.detached(priority: .userInitiated) {
                TrainingHistory(log: TrainingLog(workouts: input.workouts, external: input.external, units: input.units))
            }.value
            guard !Task.isCancelled, input.generation == training.generation else { return }
            index = snapshot
            indexRevision = UUID()
            selected.formIntersection(snapshot.rows.map(\.id))
            await applyFilters()
        }
        .task(id: filters) {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard !Task.isCancelled, input.generation == training.generation else { return }
            await applyFilters()
        }
        .task(id: health.hasRequestedAccess) { await refreshExternal() }
        .refreshable { await refreshExternal() }
    }

    private func applyFilters() async {
        guard let index else { return }
        let query = filters
        let revision = indexRevision
        let matches = await Task.detached(priority: .userInitiated) { index.matching(query) }.value
        guard !Task.isCancelled, revision == indexRevision, query == filters else { return }
        rows = matches
        appliedFilters = query
    }

    private func refreshExternal() async {
        let generation = training.generation
        guard training.allowsOwnerServices else { return }
        do {
            let workouts = try await health.allExternalWorkouts()
            guard !Task.isCancelled, training.canSync(generation) else { return }
            external = workouts
            healthError = false
        } catch {
            guard !Task.isCancelled, training.canSync(generation) else { return }
            healthError = true
        }
    }

    private func prepareExport() {
        let generation = training.generation
        let snapshot = rows
        Task {
            let csv = await Task.detached(priority: .userInitiated) { DataExport.historyCSV(snapshot) }.value
            guard generation == training.generation else { return }
            export = HistoryCSV(text: csv)
            exporting = true
        }
    }

    @ViewBuilder
    private func detail(for entry: HistoryEntry) -> some View {
        switch entry {
        case .app(let workout):
            HistoryWorkoutDetail(workout: workout, units: training.profile.units)
        case .health(let workout):
            HealthWorkoutDetailView(workout: workout, units: training.profile.units)
        }
    }

    private var comparison: some View {
        List {
            ForEach(index?.rows.filter { selected.contains($0.id) } ?? []) { row in
                Section {
                    LabeledContent("Date", value: row.entry.date.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Minutes", value: Int(row.entry.minutes.rounded()).formatted())
                    LabeledContent("Source", value: row.source.title)
                    LabeledContent("Completion", value: row.completion.title)
                    switch row.entry {
                    case .app(let workout):
                        LabeledContent("Sets", value: workout.summary.completedSets.formatted())
                        if let route = workout.route, !route.isEmpty {
                            RouteStatsRows(route: route, elapsed: workout.summary.endedAt.timeIntervalSince(workout.date),
                                           units: training.profile.units)
                        }
                        if !row.exercises.isEmpty { Text(row.exercises.formatted(.list(type: .and))) }
                    case .health(let workout):
                        if let meters = workout.distanceMeters {
                            let units = training.profile.units
                            LabeledContent("Distance", value: "\(units.displayDistance(meters: meters).formatted(.number.precision(.fractionLength(2)))) \(units.distanceUnit)")
                        }
                    }
                    NavigationLink("Workout details") { detail(for: row.entry) }
                } header: {
                    Text(row.title)
                }
            }
        }
        .navigationTitle("Compare workouts")
    }

    private var filterSheet: some View {
        NavigationStack {
            Form {
                Section("Date") {
                    dateFilter("From", selection: $filters.start)
                    dateFilter("Through", selection: $filters.end)
                }
                Picker("Activity", selection: $filters.activity) {
                    Text("Any activity").tag(nil as String?)
                    ForEach(index?.activities ?? [], id: \.self) { Text($0).tag(Optional($0)) }
                }
                Picker("Source", selection: $filters.source) {
                    Text("Any source").tag(nil as TrainingHistory.Source?)
                    ForEach(index?.sources ?? [], id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                Picker("Equipment", selection: $filters.equipment) {
                    Text("Any equipment").tag(nil as Equipment?)
                    ForEach(Equipment.inventoryOptions, id: \.self) { Text($0.displayName).tag(Optional($0)) }
                }
                Picker("Completion", selection: $filters.completion) {
                    Text("Any completion").tag(nil as TrainingHistory.Completion?)
                    ForEach(TrainingHistory.Completion.allCases) { Text($0.title).tag(Optional($0)) }
                }
                Toggle("Personal records only", isOn: $filters.recordsOnly)
                Button("Clear filters") { filters = .init(query: filters.query) }
            }
            .navigationTitle("History filters")
            .toolbar { Button("Done") { choosingFilters = false } }
        }
    }

    private func dateFilter(_ title: LocalizedStringKey, selection: Binding<Date?>) -> some View {
        VStack(alignment: .leading) {
            Toggle(title, isOn: Binding(get: { selection.wrappedValue != nil }, set: {
                selection.wrappedValue = $0 ? Date() : nil
            }))
            if selection.wrappedValue != nil {
                DatePicker(title, selection: Binding(get: { selection.wrappedValue ?? Date() },
                                                       set: { selection.wrappedValue = $0 }),
                           displayedComponents: .date)
            }
        }
    }
}

private struct HistoryWorkoutDetail: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    let workout: CompletedWorkout
    let units: UnitSystem

    var body: some View {
        WorkoutLogDetailView(workout: workout, units: units)
            .toolbar {
                if let id = workout.replay?.source?.customID,
                   let saved = training.data.customWorkouts.first(where: { $0.id == id }) {
                    Button("Preview saved workout", systemImage: "arrow.clockwise") {
                        app.start(quick: saved.plan, source: .custom(saved.id))
                    }
                }
            }
    }
}

private struct HistoryCSV: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
