import SwiftUI

extension WorkoutSection: Identifiable {
    public var id: String { rawValue }

    var editorTitle: LocalizedStringKey {
        switch self {
        case .warmUp: return "Warm-up"
        case .main: return "Exercises"
        case .coolDown: return "Cool-down"
        }
    }

    var addTitle: LocalizedStringKey {
        switch self {
        case .warmUp: return "Add warm-up"
        case .main: return "Add exercise"
        case .coolDown: return "Add cool-down"
        }
    }

    var shortTitle: LocalizedStringKey {
        switch self {
        case .warmUp: return "Warm-up"
        case .main: return "Main"
        case .coolDown: return "Cool-down"
        }
    }
}

/// Build or edit a workout: a name (or a template), warm-up / exercises / cool-down, a summary of
/// time and muscles, and each exercise set up in its own sheet.
struct CustomWorkoutEditor: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss

    @State private var workout: CustomWorkout
    @State private var addingTo: WorkoutSection?
    @State private var editingItem: UUID?
    @FocusState private var nameFocused: Bool
    private let isNew: Bool
    private let library = ExerciseLibrary.bundled

    init(workout: CustomWorkout? = nil) {
        var start = workout ?? CustomWorkout(name: "", items: [])
        start.normalize()
        _workout = State(initialValue: start)
        isNew = workout == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Workout name", text: $workout.name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .focused($nameFocused)
                        .onSubmit { nameFocused = false }
                }

                if workout.items.isEmpty {
                    templatesSection
                } else {
                    summarySection
                }

                ForEach(WorkoutSection.ordered) { section in
                    sectionView(section)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .trainingSaveAlert(training)
            .navigationTitle(isNew ? "New workout" : "Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if training.saveCustom(workout) { dismiss() }
                    }
                    .disabled(!workout.isValid)
                }
                if !workout.items.isEmpty {
                    ToolbarItem(placement: .bottomBar) { EditButton() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { nameFocused = false }
                }
            }
            .sheet(item: $addingTo) { section in
                ExercisePicker { item in
                    var item = item
                    item.section = section
                    workout.items.append(item)
                    workout.normalize()
                }
            }
            .sheet(item: Binding(get: { editingItem.map(EditingID.init) }, set: { editingItem = $0?.id })) { editing in
                if let index = workout.items.firstIndex(where: { $0.id == editing.id }) {
                    CustomItemSheet(workout: $workout, index: index, units: training.profile.units)
                }
            }
        }
    }

    // MARK: Templates and summary

    private var templatesSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DesignTokens.spaceXS) {
                    ForEach(CustomTemplates.all) { template in
                        Button {
                            let name = workout.name
                            workout = template.workout(equipment: training.profile.equipment,
                                                       workingWeights: training.profile.workingWeights)
                            if !name.trimmingCharacters(in: .whitespaces).isEmpty { workout.name = name }
                            else { workout.name = String(localized: String.LocalizationValue(template.name)) }
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Image(systemName: template.symbol)
                                    .font(.title3)
                                    .foregroundStyle(DesignTokens.accent)
                                Text(LocalizedStringKey(template.name)).font(.subheadline.weight(.semibold))
                                Text(LocalizedStringKey(template.summary))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2, reservesSpace: true)
                            }
                            .frame(width: 130, alignment: .leading)
                            .padding(DesignTokens.spaceSM)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, DesignTokens.spaceXXS)
            }
            .listRowInsets(EdgeInsets(top: 0, leading: DesignTokens.spaceMD, bottom: 0, trailing: DesignTokens.spaceMD))
        } header: {
            Text("Start from a template")
        } footer: {
            Text("Or add exercises yourself below. Templates use the equipment you own.")
        }
    }

    private var summarySection: some View {
        let plan = workout.plan
        let minutes = Int((WorkoutEstimate.seconds(for: plan) / 60).rounded())
        let muscles = workout.muscleSets().prefix(6)
        return Section {
            HStack {
                stat("\(minutes) min", "Time", "clock")
                Divider()
                stat("\(plan.totalSets)", "Sets", "square.stack.3d.up")
                Divider()
                stat("\(workout.items.count)", "Exercises", "list.bullet")
            }
            .frame(maxWidth: .infinity)
            if !muscles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DesignTokens.spaceXS) {
                        ForEach(Array(muscles), id: \.muscle) { entry in
                            Text("\(Text(LocalizedStringKey(entry.muscle.title))) \(Self.setsText(entry.sets))")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, DesignTokens.spaceXS)
                                .padding(.vertical, DesignTokens.spaceXXS)
                                .background(DesignTokens.accent.opacity(0.12 + 0.5 * min(entry.sets / 12, 1)), in: Capsule())
                        }
                    }
                }
            }
        } header: {
            Text("Summary")
        } footer: {
            if !muscles.isEmpty {
                Text("Sets per muscle in the main part: main muscles count a full set, helpers half.")
            }
        }
    }

    private func stat(_ value: String, _ label: LocalizedStringKey, _ symbol: String) -> some View {
        VStack(spacing: 2) {
            Label(value, systemImage: symbol)
                .font(.headline.monospacedDigit())
                .labelStyle(.titleAndIcon)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    static func setsText(_ sets: Double) -> String {
        sets.rounded() == sets ? String(Int(sets)) : String(format: "%.1f", sets)
    }

    // MARK: Sections

    private func range(of section: WorkoutSection) -> Range<Int> {
        let indices = workout.items.indices.filter { workout.items[$0].resolvedSection == section }
        guard let first = indices.first, let last = indices.last else {
            let start = workout.items.firstIndex { WorkoutSection.ordered.firstIndex(of: $0.resolvedSection)! > WorkoutSection.ordered.firstIndex(of: section)! } ?? workout.items.count
            return start..<start
        }
        return first..<(last + 1)
    }

    @ViewBuilder
    private func sectionView(_ section: WorkoutSection) -> some View {
        let range = range(of: section)
        let groups = workout.supersetGroups
        Section {
            ForEach(range, id: \.self) { index in
                let item = workout.items[index]
                CustomItemRow(item: item, exercise: library.exercise(id: item.exerciseID),
                              units: training.profile.units, supersetGroup: groups[index])
                    .contentShape(Rectangle())
                    .onTapGesture { editingItem = item.id }
                    .swipeActions(edge: .leading) {
                        Button { duplicate(at: index) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            .tint(DesignTokens.accent)
                    }
                    .contextMenu {
                        Button("Edit", systemImage: "slider.horizontal.3") { editingItem = item.id }
                        Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(at: index) }
                        Menu("Move to") {
                            ForEach(WorkoutSection.ordered.filter { $0 != section }) { target in
                                Button(target.shortTitle) { move(index, to: target) }
                            }
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) { workout.items.remove(at: index) }
                    }
            }
            .onDelete { offsets in
                workout.items.remove(atOffsets: IndexSet(offsets.map { $0 + range.lowerBound }))
            }
            .onMove { offsets, destination in
                workout.items.move(fromOffsets: IndexSet(offsets.map { $0 + range.lowerBound }),
                                   toOffset: destination + range.lowerBound)
            }
            Button(section.addTitle, systemImage: "plus.circle.fill") {
                nameFocused = false
                addingTo = section
            }
        } header: {
            Text(section.editorTitle)
        } footer: {
            if section == .main, !range.isEmpty {
                Text("Tap an exercise to change its sets, weight and rest, or to superset it with the next one. Swipe right to duplicate.")
            }
        }
    }

    private func duplicate(at index: Int) {
        var copy = workout.items[index]
        copy.id = UUID()
        copy.supersetWithNext = nil
        workout.items.insert(copy, at: index + 1)
    }

    private func move(_ index: Int, to section: WorkoutSection) {
        workout.items[index].section = section
        workout.items[index].supersetWithNext = nil
        workout.normalize()
    }
}

private struct EditingID: Identifiable { let id: UUID }

/// A compact row: name, "3 × 10 · 25 lb · 60 s rest", superset badge.
private struct CustomItemRow: View {
    let item: CustomItem
    let exercise: Exercise?
    let units: UnitSystem
    let supersetGroup: Int?

    var body: some View {
        HStack(spacing: DesignTokens.spaceSM) {
            if supersetGroup != nil {
                Capsule().fill(DesignTokens.accent).frame(width: 4)
            }
            Image(systemName: exercise?.symbol ?? "figure.mixed.cardio")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(DesignTokens.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise?.name ?? item.exerciseID).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let supersetGroup {
                Text("Superset \(supersetGroup) · \(item.sets)×")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DesignTokens.accent)
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = []
        switch item.goal {
        case .reps(let reps): parts.append("\(item.sets) × \(reps)")
        case .seconds(let seconds): parts.append("\(item.sets) × \(ActiveWorkoutView.clock(TimeInterval(seconds)))")
        }
        if let weight = item.weight { parts.append("\(WeightFinder.number(weight)) \(units.weightUnit)") }
        if item.isSupersetWithNext {
            parts.append(String(localized: "then next"))
        } else if item.restSeconds > 0 {
            parts.append(String(localized: "\(item.restSeconds) s rest"))
        }
        return parts.joined(separator: " · ")
    }
}

/// One exercise's settings in a sheet: sets, reps or time, weight (with the weight finder), rest,
/// superset, section; duplicate or remove.
private struct CustomItemSheet: View {
    @Binding var workout: CustomWorkout
    let index: Int
    let units: UnitSystem

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    private let library = ExerciseLibrary.bundled

    private var item: Binding<CustomItem> { $workout.items[index] }
    private var exercise: Exercise? { library.exercise(id: item.wrappedValue.exerciseID) }
    private var canLink: Bool {
        index < workout.items.count - 1 && workout.items[index + 1].resolvedSection == item.wrappedValue.resolvedSection
    }

    var body: some View {
        NavigationStack {
            Form {
                if workout.supersetGroups[index] != nil {
                    Section {
                        Stepper("Rounds: \(workout.rounds(ofSupersetContaining: index))",
                                value: Binding(get: { workout.rounds(ofSupersetContaining: index) },
                                               set: { workout.setRounds($0, ofSupersetContaining: index) }),
                                in: CustomItem.setRange)
                        let last = workout.supersetRange(containing: index).upperBound
                        Stepper("Rest after each round: \(workout.items[last].restSeconds) s",
                                value: $workout.items[last].restSeconds, in: CustomItem.restRange, step: 15)
                    } header: {
                        Text("Superset \(workout.supersetGroups[index] ?? 0)")
                    } footer: {
                        Text("Repeats every exercise in the superset this many times. During a workout, tap Add a round for one more.")
                    }
                }
                Section {
                    Stepper("Sets: \(item.wrappedValue.sets)", value: item.sets, in: CustomItem.setRange)
                    switch item.wrappedValue.goal {
                    case .reps(let reps):
                        Stepper("Reps: \(reps)", value: Binding(get: { reps }, set: { item.wrappedValue.goal = .reps($0) }),
                                in: CustomItem.repRange)
                    case .seconds(let seconds):
                        Stepper("Time: \(ActiveWorkoutView.clock(TimeInterval(seconds)))",
                                value: Binding(get: { seconds }, set: { item.wrappedValue.goal = .seconds($0) }),
                                in: CustomItem.secondsRange, step: seconds >= 120 ? 60 : 5)
                    }
                    if exercise?.isWeighted == true, let exercise {
                        Stepper("Weight: \(item.wrappedValue.weight.map { WeightFinder.number($0) + " " + units.weightUnit } ?? "—")",
                                value: Binding(get: { item.wrappedValue.weight ?? 0 },
                                               set: { item.wrappedValue.weight = $0 > 0 ? $0 : nil }),
                                in: 0...1000, step: units.weightIncrement)
                        NavigationLink {
                            WeightFinderView(exercise: exercise)
                        } label: {
                            Label("Find my weight", systemImage: "scalemass")
                        }
                    }
                    Stepper(item.wrappedValue.isSupersetWithNext && canLink ? "Rest: none (superset)" : "Rest: \(item.wrappedValue.restSeconds) s",
                            value: item.restSeconds, in: CustomItem.restRange, step: 15)
                        .disabled(item.wrappedValue.isSupersetWithNext && canLink)
                }
                Section {
                    if canLink {
                        Toggle("Superset with next", isOn: Binding(
                            get: { item.wrappedValue.isSupersetWithNext },
                            set: { item.wrappedValue.supersetWithNext = $0 }))
                    }
                    Picker("Part", selection: Binding(
                        get: { item.wrappedValue.resolvedSection },
                        set: { section in
                            let id = item.wrappedValue.id
                            item.wrappedValue.section = section
                            item.wrappedValue.supersetWithNext = nil
                            workout.normalize()
                            _ = id
                            dismiss()
                        })) {
                        ForEach(WorkoutSection.ordered) { Text($0.shortTitle).tag($0) }
                    }
                } footer: {
                    if canLink {
                        Text("A superset does one set of each exercise back to back, resting only after the round.")
                    }
                }
                if let exercise {
                    Section {
                        NavigationLink {
                            ExerciseDetailView(exercise: exercise)
                        } label: {
                            Label("How to do it", systemImage: "info.circle")
                        }
                    }
                }
                Section {
                    Button("Remove from workout", systemImage: "trash", role: .destructive) {
                        workout.items.remove(at: index)
                        dismiss()
                    }
                }
            }
            .navigationTitle(exercise?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            // A weight saved in the weight finder fills in here.
            .onChange(of: training.profile.workingWeights[item.wrappedValue.exerciseID]) { _, found in
                if let found { item.wrappedValue.weight = found }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// A saved custom workout: its exercises, Start, Edit and Delete.
struct CustomWorkoutDetailView: View {
    let workout: CustomWorkout
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false

    /// The latest saved copy (it changes after an edit).
    private var current: CustomWorkout {
        training.data.customWorkouts.first { $0.id == workout.id } ?? workout
    }

    private var canStart: Bool {
        let plan = app.easedForSoreSpots(current.plan).plan
        return training.data.customWorkouts.contains(where: { $0.id == current.id }) &&
            WorkoutRequirements(plan: plan, profile: training.profile).fitsEquipment
    }

    var body: some View {
        SessionDetailView(plan: current.plan, isDone: false, canStart: canStart) {
            app.start(quick: current.plan, skipPreview: true, source: .custom(current.id))
        }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    WorkoutFavoriteButton(id: .custom(current.id))
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Edit", systemImage: "pencil") { editing = true }
                        Button("Duplicate", systemImage: "plus.square.on.square") {
                            training.saveCustom(current.duplicated(name: String(localized: "\(current.name) copy")))
                            dismiss()
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").accessibilityLabel("More")
                    }
                }
            }
            .sheet(isPresented: $editing) { CustomWorkoutEditor(workout: current) }
            .confirmationDialog("Delete \(current.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete workout", role: .destructive) {
                    training.deleteCustom(id: current.id)
                    dismiss()
                }
            } message: {
                Text("Workouts you already did with it stay in your history.")
            }
    }
}
