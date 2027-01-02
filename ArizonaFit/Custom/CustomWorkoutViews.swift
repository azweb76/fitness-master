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
/// time and muscles, and each exercise set up in its own sheet. Opened in place from the workouts list, it is the
/// saved workout's own screen, with Start and the workout's other actions.
struct CustomWorkoutEditor: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dismiss) private var dismiss

    @State private var workout: CustomWorkout
    @State private var addingTo: ExerciseAddition?
    @State private var editingItem: EditingID?
    @State private var replacingItem: EditingID?
    @State private var editingSuperset: EditingID?
    @State private var showingDetails: EditingID?
    /// What was last saved, to tell whether there are unsaved edits.
    @State private var baseline: CustomWorkout
    @State private var confirmDiscard = false
    @State private var confirmDelete = false
    @State private var blockedDeletion: BlockedWorkoutDeletion?
    @State private var editMode = EditMode.inactive
    @State private var selecting = false
    @State private var saving = false
    @State private var selectedBlocks: Set<UUID> = []
    @GestureState private var draggedExercise: UUID?
    @State private var dropPlacement: ExerciseDropPlacement?
    @State private var dropFrames: [ExerciseDropZone: CGRect] = [:]
    @FocusState private var nameFocused: Bool
    private let isNew: Bool
    /// Pushed from the workouts list as the workout's own screen, not shown in a sheet.
    private let opensInPlace: Bool
    /// The exercise to open once the editor is on screen.
    private let openingItemID: UUID?
    private let onSaveDraft: ((CustomWorkout) -> Void)?
    private let library = ExerciseLibrary.bundled

    /// `editing` opens one exercise's settings straight away.
    init(workout: CustomWorkout? = nil, addingFor muscle: Muscle? = nil, editing itemID: UUID? = nil, opensInPlace: Bool = false,
         onSaveDraft: ((CustomWorkout) -> Void)? = nil) {
        self.onSaveDraft = onSaveDraft
        var start = workout ?? CustomWorkout(name: "", items: [])
        start.normalize()
        _workout = State(initialValue: start)
        _baseline = State(initialValue: start)
        _addingTo = State(initialValue: muscle.map { ExerciseAddition(section: .main, muscle: $0) })
        openingItemID = itemID
        isNew = workout == nil
        self.opensInPlace = opensInPlace && workout != nil && onSaveDraft == nil
    }

    private var hasChanges: Bool {
        Self.hasUnsavedChanges(workout, comparedWith: baseline,
                               defaultLocationID: training.profile.defaultEquipmentLocation.id)
    }

    /// The location picker shows the default location for a workout without one, and Save stores it,
    /// so that alone is not an edit.
    nonisolated static func hasUnsavedChanges(_ workout: CustomWorkout, comparedWith baseline: CustomWorkout,
                                              defaultLocationID: String) -> Bool {
        var edited = workout
        var saved = baseline
        edited.equipmentLocationID = edited.equipmentLocationID ?? defaultLocationID
        saved.equipmentLocationID = saved.equipmentLocationID ?? defaultLocationID
        return edited != saved
    }

    /// The saved copy to show when it changes elsewhere, such as new targets saved after doing the workout.
    /// Nil while there are unsaved edits, which stay as they are.
    nonisolated static func refreshed(_ workout: CustomWorkout, comparedWith baseline: CustomWorkout,
                                      latest: CustomWorkout?, defaultLocationID: String) -> CustomWorkout? {
        guard var latest, !hasUnsavedChanges(workout, comparedWith: baseline, defaultLocationID: defaultLocationID)
        else { return nil }
        latest.normalize()
        return latest
    }

    /// The saved workout, once it is in the store.
    private var savedCopy: CustomWorkout? {
        opensInPlace ? training.data.customWorkouts.first { $0.id == workout.id } : nil
    }

    private var canStart: Bool {
        guard savedCopy != nil, !workout.items.isEmpty, !saving else { return false }
        return !hasChanges || (workout.isValid && location != nil)
    }

    private var locationID: Binding<String> {
        Binding {
            workout.equipmentLocationID ?? training.profile.defaultEquipmentLocation.id
        } set: { id in
            workout.equipmentLocationID = id
        }
    }

    private var location: EquipmentLocation? {
        training.profile.equipmentLocation(locationID.wrappedValue)
    }

    var body: some View {
        if opensInPlace {
            // The back button would leave edits behind without asking, so Cancel and Save take its place.
            // The tab bar would cover Reorder and Select at the bottom.
            form.navigationBarBackButtonHidden(true)
                .toolbar(.hidden, for: .tabBar)
                .onChange(of: savedCopy) { _, latest in
                    guard let latest = Self.refreshed(workout, comparedWith: baseline, latest: latest,
                                                      defaultLocationID: training.profile.defaultEquipmentLocation.id)
                    else { return }
                    workout = latest
                    baseline = latest
                }
        } else {
            NavigationStack { form }
                .interactiveDismissDisabled(saving)
                .task {
                    // Wait for this sheet to finish sliding up before asking for another on top of it.
                    guard let openingItemID else { return }
                    do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
                    if editingItem == nil, addingTo == nil { editingItem = EditingID(id: openingItemID) }
                }
        }
    }

    private var form: some View {
            Form {
                if opensInPlace, savedCopy != nil {
                    Section {
                        WorkoutPlansLine(plans: training.data.plans(containing: workout.id).map(\.name))
                            .font(.subheadline)
                    }
                }
                Section {
                    TextField("Workout name", text: $workout.name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .focused($nameFocused)
                        .onSubmit { nameFocused = false }
                    Picker("Location", selection: locationID) {
                        if location == nil {
                            Text("Choose a location").tag(locationID.wrappedValue)
                        }
                        ForEach(training.profile.equipmentLocations) { location in
                            Text(location.displayName).tag(location.id)
                        }
                    }
                    if !selecting && !editMode.isEditing {
                        Button("Search exercises", systemImage: "magnifyingglass") {
                            nameFocused = false
                            addingTo = ExerciseAddition(section: .main)
                        }
                        .disabled(location == nil)
                    }
                } footer: {
                    if let location, workout.items.contains(where: { item in
                        library.exercise(id: item.exerciseID)?.isAvailable(with: location.equipment) == false
                    }) {
                        Text("Some exercises require equipment that isn’t available at \(location.displayName).")
                    }
                }

                if !workout.items.isEmpty {
                    summarySection
                } else if isNew, let location {
                    templatesSection(at: location)
                }

                ForEach(WorkoutSection.ordered) { section in
                    sectionView(section)
                    if section == .main {
                        PlannedMuscleMap(workload: PlannedMuscleWorkload(workout: workout.plan), period: .workout,
                                         onAddExercises: canAddFromMap ? addExercises : nil,
                                         onEditExercise: canAddFromMap ? editExercise : nil)
                            .environment(\.exerciseLocationID, locationID.wrappedValue)
                    }
                }
            }
            .disabled(saving)
            .scrollDismissesKeyboard(.interactively)
            .trainingSaveAlert(training)
            .navigationTitle(isNew ? "New workout" : opensInPlace ? "Edit" : "Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if opensInPlace, savedCopy != nil, !selecting, !editMode.isEditing {
                    Button(action: startWorkout) {
                        Text(Self.startTitle(hasChanges: hasChanges)).font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canStart)
                    .padding(DesignTokens.spaceMD)
                    .background(.regularMaterial)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if opensInPlace && hasChanges { confirmDiscard = true } else { dismiss() }
                    }
                    .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView().accessibilityLabel("Saving workout")
                    } else {
                        Button("Save") {
                            var saved = workout
                            saved.equipmentLocationID = locationID.wrappedValue
                            if let onSaveDraft {
                                onSaveDraft(saved)
                                dismiss()
                            } else {
                                saving = true
                                Task {
                                    let didSave = await training.saveCustomInBackground(saved)
                                    saving = false
                                    if didSave { dismiss() }
                                }
                            }
                        }
                        .disabled(!workout.isValid || location == nil)
                    }
                }
                if opensInPlace, savedCopy != nil {
                    ToolbarItemGroup(placement: .primaryAction) {
                        WorkoutFavoriteButton(id: .custom(workout.id))
                        Menu {
                            // A copy is made of the saved workout, so it waits until the edits are saved or cancelled.
                            Button("Duplicate", systemImage: "plus.square.on.square") { duplicate() }
                                .disabled(hasChanges || saving)
                            Button("Delete", systemImage: "trash", role: .destructive) { askToDelete() }
                                .disabled(saving)
                        } label: {
                            Image(systemName: "ellipsis.circle").accessibilityLabel("More")
                        }
                    }
                }
                if !workout.items.isEmpty {
                    ToolbarItemGroup(placement: .bottomBar) {
                        if selecting {
                            Button("Cancel") { finishSelection() }
                            Spacer()
                            Button("Create Superset") { createSuperset() }
                                .disabled(!canCreateSuperset)
                        } else {
                            Button(editMode.isEditing ? "Done" : "Reorder") {
                                withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                            }
                            Spacer()
                            Button("Select") {
                                editMode = .inactive
                                selecting = true
                            }
                        }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { nameFocused = false }
                }
            }
            .environment(\.editMode, $editMode)
            .onChange(of: draggedExercise) { _, id in
                if id == nil { dropPlacement = nil }
            }
            .sheet(item: $addingTo) { addition in
                ExercisePicker(equipmentLocationID: locationID.wrappedValue, initialMuscle: addition.muscle) { item in
                    var item = item
                    item.section = addition.section
                    workout.items.append(item)
                    workout.normalize()
                }
            }
            .sheet(item: $editingItem) { editing in
                if let item = workout.items.first(where: { $0.id == editing.id }) {
                    CustomItemSheet(workout: $workout, originalItem: item, units: training.profile.units,
                                    locationID: locationID.wrappedValue)
                }
            }
            .sheet(item: $replacingItem) { editing in
                if let original = workout.items.first(where: { $0.id == editing.id }) {
                    ExercisePicker(equipmentLocationID: locationID.wrappedValue, replacing: original,
                                   replacingInSuperset: workout.superset(containing: original.id) != nil) { updated in
                        if workout.replaceExercise(original.id, with: updated) { replacingItem = nil }
                    }
                }
            }
            .sheet(item: $editingSuperset) { editing in
                SupersetEditor(workout: $workout, groupID: editing.id, units: training.profile.units,
                               locationID: locationID.wrappedValue)
            }
            .sheet(item: $showingDetails) { editing in
                if let item = workout.items.first(where: { $0.id == editing.id }),
                   let exercise = library.exercise(id: item.exerciseID) {
                    NavigationStack {
                        ExerciseDetailView(exercise: exercise, ownedEquipment: location?.equipment ?? [])
                            .environment(\.exerciseLocationID, locationID.wrappedValue)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) { Button("Done") { showingDetails = nil } }
                            }
                    }
                }
            }
            .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .confirmationDialog("Delete \(baseline.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete workout", role: .destructive) {
                    // A plan may have started using it since the menu was opened.
                    let plans = training.data.plans(containing: workout.id).map(\.name)
                    if training.deleteCustom(id: workout.id) { dismiss() }
                    else if !plans.isEmpty { blockedDeletion = BlockedWorkoutDeletion(name: baseline.name, plans: plans) }
                }
            } message: {
                Text("Workouts you already did with it stay in your history.")
            }
            .workoutInPlansAlert($blockedDeletion)
    }

    /// Start uses the saved workout. With unsaved edits it saves them first, so nothing is lost or left behind.
    static func startTitle(hasChanges: Bool) -> LocalizedStringKey {
        hasChanges ? "Save and Start" : "Start"
    }

    private func startWorkout() {
        guard canStart else { return }
        guard hasChanges else { launchSaved(); return }
        var saved = workout
        saved.equipmentLocationID = locationID.wrappedValue
        saving = true
        Task {
            let didSave = await training.saveCustomInBackground(saved)
            saving = false
            guard didSave else { return }
            workout = saved
            baseline = saved
            launchSaved()
        }
    }

    private func launchSaved() {
        guard let saved = savedCopy else { return }
        app.start(quick: saved.plan, skipPreview: true, source: .custom(saved.id))
    }

    private func duplicate() {
        guard let saved = savedCopy else { return }
        let copy = saved.duplicated(name: String(localized: "\(saved.name) copy"))
        Task { if await training.saveCustomInBackground(copy) { dismiss() } }
    }

    private func askToDelete() {
        let plans = training.data.plans(containing: workout.id).map(\.name)
        if plans.isEmpty { confirmDelete = true }
        else { blockedDeletion = BlockedWorkoutDeletion(name: baseline.name, plans: plans) }
    }

    private var canAddFromMap: Bool { location != nil && !selecting && !editMode.isEditing }

    private func addExercises(for muscle: Muscle) {
        guard canAddFromMap else { return }
        nameFocused = false
        addingTo = ExerciseAddition(section: .main, muscle: muscle)
    }

    private func templatesSection(at location: EquipmentLocation) -> some View {
        Section {
            ForEach(CustomTemplates.all) { template in
                Button {
                    let starter = template.workout(at: location, workingWeights: training.profile.workingWeights)
                    workout.items = starter.items
                    workout.equipmentLocationID = starter.equipmentLocationID
                    workout.kind = starter.kind
                    if workout.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        workout.name = String(localized: String.LocalizationValue(starter.name))
                    }
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                            Text(LocalizedStringKey(template.name))
                            Text(LocalizedStringKey(template.summary)).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: template.symbol)
                    }
                }
            }
        } header: {
            Text("Start from a template")
        } footer: {
            Text("Exercises are selected using the equipment at \(location.displayName). You can edit them before saving.")
        }
    }

    private var summarySection: some View {
        let plan = workout.plan
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return Section {
            layout {
                if plan.hasUnlimitedRounds {
                    stat(String(localized: "Unlimited"), "Rounds", "repeat")
                } else {
                    let minutes = Int((WorkoutEstimate.seconds(for: plan) / 60).rounded())
                    stat("\(minutes) min", "Time", "clock")
                    Divider()
                    stat("\(plan.totalSets)", "Sets", "square.stack.3d.up")
                }
                Divider()
                stat("\(workout.items.count)", "Exercises", "list.bullet")
            }
            .frame(maxWidth: .infinity)
        } header: {
            Text("Summary")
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

    // MARK: Sections

    @ViewBuilder
    private func sectionView(_ section: WorkoutSection) -> some View {
        let blocks = workout.exerciseBlocks.filter { $0.section == section }
        Section {
            if selecting {
                ForEach(blocks) { selectionRow($0) }
            } else if editMode.isEditing {
                ForEach(blocks) { block in
                    if let group = block.superset {
                        VStack(alignment: .leading) {
                            supersetHeading(group).disabled(true)
                            ForEach(block.items) { exerciseRow($0, group: group) }
                        }
                        .supersetRowBackground(start: true, end: true)
                    } else if let item = block.items.first {
                        exerciseRow(item)
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.filter(blocks.indices.contains).flatMap { blocks[$0].items.map(\.id) }
                    workout.removeExercises(Set(ids))
                }
                .onMove { offsets, destination in
                    var ids = blocks.map(\.id)
                    guard offsets.allSatisfy(ids.indices.contains), (0...ids.count).contains(destination) else { return }
                    ids.move(fromOffsets: offsets, toOffset: destination)
                    workout.reorderBlocks(in: section, orderedIDs: ids)
                }
            } else {
                ForEach(blocks) { block in
                    if let group = block.superset {
                        supersetRows(block, group: group)
                    } else if let item = block.items.first {
                        dropZone(.exercise(item.id)) { exerciseRow(item) }
                    }
                }
            }
            if !selecting {
                dropZone(.sectionEnd(section)) {
                    Button(section.addTitle, systemImage: "plus.circle.fill") {
                        nameFocused = false
                        addingTo = ExerciseAddition(section: section)
                    }
                    .disabled(location == nil || editMode.isEditing)
                }
            }
        } header: {
            Text(section.editorTitle)
        } footer: {
            if selecting && !blocks.isEmpty {
                Text("Select exercises from one section to create a superset.")
            }
        }
    }

    private var canCreateSuperset: Bool {
        let blocks = workout.exerciseBlocks.filter { selectedBlocks.contains($0.id) }
        return blocks.count > 1 || (blocks.count == 1 && blocks.first?.superset == nil)
    }

    private func finishSelection() {
        selecting = false
        selectedBlocks.removeAll()
    }

    private func createSuperset() {
        let existing = Set(workout.exerciseBlocks.map(\.id))
        guard workout.makeSuperset(blockIDs: selectedBlocks) else { return }
        finishSelection()
        if let group = workout.exerciseBlocks.first(where: { $0.superset != nil && !existing.contains($0.id) }) {
            editingSuperset = EditingID(id: group.id)
        }
    }

    private func selectionRow(_ block: CustomWorkoutBlock) -> some View {
        let selected = selectedBlocks.contains(block.id)
        let section = workout.exerciseBlocks.first { selectedBlocks.contains($0.id) }?.section
        return Button {
            if selected { selectedBlocks.remove(block.id) } else { selectedBlocks.insert(block.id) }
        } label: {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? DesignTokens.accent : .secondary)
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    if block.superset != nil { Text("Superset").font(.subheadline.weight(.semibold)) }
                    Text(ListFormatter.localizedString(byJoining: block.items.map {
                        library.exercise(id: $0.exerciseID)?.name ?? $0.exerciseID
                    }))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .disabled(section != nil && section != block.section)
    }

    /// Opens an exercise tapped in the muscle map.
    private func editExercise(_ exerciseID: String) {
        let item = workout.items.first { $0.exerciseID == exerciseID && $0.resolvedSection == .main }
        editingItem = item.map { EditingID(id: $0.id) }
    }

    private func supersetHeading(_ group: CustomSuperset) -> some View {
        Button {
            editingSuperset = EditingID(id: group.id)
        } label: {
            HStack {
                Label("Superset", systemImage: "rectangle.stack").font(.headline)
                Spacer()
                Text(group.unlimitedRounds == true
                     ? "Unlimited rounds · \(group.restSeconds) s rest"
                     : "\(group.rounds) rounds · \(group.restSeconds) s rest")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func supersetRows(_ block: CustomWorkoutBlock, group: CustomSuperset) -> some View {
        dropZone(.supersetHeader(group.id)) { supersetHeading(group) }
            .supersetRowBackground(start: true)
        ForEach(block.items) { item in
            dropZone(.exercise(item.id)) { exerciseRow(item, group: group) }
                .supersetRowBackground(end: block.items.count > 1 && item.id == block.items.last?.id)
        }
        if block.items.count == 1 {
            dropZone(.supersetEnd(group.id)) {
                Text("Drag another exercise here to add it to this superset.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .supersetRowBackground(end: true)
        }
    }

    private func dropZone<Content: View>(_ zone: ExerciseDropZone, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: dropPlacement?.upperHalf == true ? .top : .bottom) {
                if dropPlacement?.zone == zone {
                    Capsule()
                        .fill(DesignTokens.accent)
                        .frame(height: 3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dropFrames[zone] = $0 }
            .onDisappear { dropFrames[zone] = nil }
    }

    private func exercisePlacement(at point: CGPoint, moving id: UUID) -> ExerciseDropPlacement? {
        guard !editMode.isEditing, !selecting,
              let (zone, frame) = nearestDropZone(to: point) else { return nil }
        let blocks = workout.exerciseBlocks
        guard let source = blocks.first(where: { $0.items.contains { $0.id == id } }) else { return nil }
        let offset = point.y - frame.midY
        let upperHalf: Bool
        if let dropPlacement, dropPlacement.zone == zone, abs(offset) <= ExerciseDropPlacement.midpointTolerance {
            upperHalf = dropPlacement.upperHalf
        } else {
            upperHalf = offset < 0
        }
        let destination: ExerciseDropPlacement.Destination
        switch zone {
        case .supersetHeader(let group), .supersetEnd(let group):
            guard let block = blocks.first(where: { $0.superset?.id == group }) else { return nil }
            let first = zone == .supersetHeader(group) ? block.items.first(where: { $0.id != id })?.id : nil
            destination = .superset(group, before: first)
        case .exercise(let target):
            guard let index = blocks.firstIndex(where: { $0.items.contains { $0.id == target } }),
                  let memberIndex = blocks[index].items.firstIndex(where: { $0.id == target }) else { return nil }
            let block = blocks[index]
            if let group = block.superset {
                let members = upperHalf ? block.items[memberIndex...] : block.items.dropFirst(memberIndex + 1)
                destination = .superset(group.id, before: members.first(where: { $0.id != id })?.id)
            } else {
                guard source.superset != nil else { return nil }
                let next = blocks.dropFirst(index + 1).first { $0.section == block.section }
                destination = .standalone(block.section, before: upperHalf ? block.id : next?.id)
            }
        case .sectionEnd(let section):
            guard source.superset != nil else { return nil }
            destination = .standalone(section, before: nil)
        }
        return ExerciseDropPlacement(zone: zone, upperHalf: upperHalf, destination: destination)
    }

    private func nearestDropZone(to point: CGPoint) -> (ExerciseDropZone, CGRect)? {
        var nearest: (zone: ExerciseDropZone, frame: CGRect, distance: CGFloat)?
        for (zone, frame) in dropFrames where !frame.isEmpty && frame.minX <= point.x && point.x <= frame.maxX {
            let distance = max(frame.minY - point.y, point.y - frame.maxY, 0)
            guard distance <= ExerciseDropPlacement.verticalTolerance else { continue }
            if let nearest, distance > nearest.distance || (distance == nearest.distance && frame.minY >= nearest.frame.minY) {
                continue
            }
            nearest = (zone, frame, distance)
        }
        return nearest.map { ($0.zone, $0.frame) }
    }

    private func exerciseDrag(for id: UUID) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($draggedExercise) { _, current, _ in current = id }
            .onChanged { value in
                let placement = exercisePlacement(at: value.location, moving: id)
                if placement != dropPlacement { dropPlacement = placement }
            }
            .onEnded { value in
                defer { dropPlacement = nil }
                switch exercisePlacement(at: value.location, moving: id)?.destination {
                case .superset(let group, let next):
                    workout.addExercise(id, toSuperset: group, before: next)
                case .standalone(let section, let next):
                    workout.extractExercise(id, to: section, before: next)
                case nil:
                    break
                }
            }
    }

    @ViewBuilder
    private func exerciseRow(_ item: CustomItem, group: CustomSuperset? = nil) -> some View {
        let row = CustomItemRow(item: item, exercise: library.exercise(id: item.exerciseID),
                                units: training.profile.units, group: group)
        if editMode.isEditing {
            row
        } else {
            // At the largest text sizes the buttons go under the name, which needs the full width.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: DesignTokens.spaceXS))
                : AnyLayout(HStackLayout(spacing: DesignTokens.spaceXS))
            layout {
                Button { editingItem = EditingID(id: item.id) } label: {
                    row.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                HStack(spacing: dynamicTypeSize.isAccessibilitySize ? DesignTokens.spaceMD : DesignTokens.spaceXS) {
                    if let exercise = library.exercise(id: item.exerciseID) {
                        Button { showingDetails = EditingID(id: item.id) } label: {
                            Image(systemName: "info.circle")
                                .foregroundStyle(DesignTokens.accent)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Details for \(exercise.name)")
                    }
                    Menu {
                        Button("Edit", systemImage: "slider.horizontal.3") { editingItem = EditingID(id: item.id) }
                        Button("Replace exercise", systemImage: "arrow.left.arrow.right") { replacingItem = EditingID(id: item.id) }
                            .disabled(location == nil)
                        Button("Duplicate", systemImage: "plus.square.on.square") { workout.duplicateExercise(item.id) }
                        Menu("Move to") {
                            ForEach(WorkoutSection.ordered.filter { $0 != item.resolvedSection }) { target in
                                Button(target.shortTitle) { workout.moveExercise(item.id, to: target) }
                            }
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) { workout.removeExercises([item.id]) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("More")
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(draggedExercise == item.id ? DesignTokens.accent : Color.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Drag exercise")
                        .highPriorityGesture(exerciseDrag(for: item.id))
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if group != nil {
                    Button {
                        workout.extractExercise(item.id)
                    } label: {
                        Label("Remove from Superset", systemImage: "rectangle.stack.badge.minus")
                    }
                    .tint(DesignTokens.accent)
                } else {
                    Button {
                        workout.makeSuperset(blockIDs: [item.id])
                    } label: {
                        Label("Create Superset", systemImage: "rectangle.stack.badge.plus")
                    }
                    .tint(DesignTokens.accent)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    workout.removeExercises([item.id])
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                Button {
                    workout.duplicateExercise(item.id)
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                .tint(DesignTokens.accent)
            }
        }
    }

}

private struct EditingID: Identifiable { let id: UUID }

/// A workout to edit, and the exercise in it that was tapped.
struct CustomWorkoutEdit: Identifiable {
    let workout: CustomWorkout
    var itemID: UUID? = nil
    var id: UUID { workout.id }
}

private enum ExerciseDropZone: Hashable {
    case supersetHeader(UUID)
    case supersetEnd(UUID)
    case exercise(UUID)
    case sectionEnd(WorkoutSection)
}

private struct ExerciseDropPlacement: Equatable {
    static let verticalTolerance: CGFloat = 32
    static let midpointTolerance: CGFloat = 8

    enum Destination: Equatable {
        case superset(UUID, before: UUID?)
        case standalone(WorkoutSection, before: UUID?)
    }

    let zone: ExerciseDropZone
    let upperHalf: Bool
    let destination: Destination
}

private struct ExerciseAddition: Identifiable {
    let section: WorkoutSection
    var muscle: Muscle? = nil
    var id: WorkoutSection { section }
}

/// A compact row: name, "3 × 10 · 25 lb · 60 s rest", superset badge.
private struct CustomItemRow: View {
    let item: CustomItem
    let exercise: Exercise?
    let units: UnitSystem
    let group: CustomSuperset?
    var showsDisclosureIndicator = true

    var body: some View {
        HStack(spacing: DesignTokens.spaceSM) {
            Image(systemName: exercise?.symbol ?? "figure.mixed.cardio")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(DesignTokens.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(exercise?.name ?? item.exerciseID).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if showsDisclosureIndicator {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = []
        let unlimited = group?.unlimitedRounds == true
        switch item.goal {
        case .reps(let reps):
            if unlimited {
                if item.repsBySet?.isEmpty == false {
                    parts.append(String(localized: "Reps vary by round"))
                } else {
                    parts.append(Plural.count(reps, "rep"))
                }
            } else if let overrides = item.repsBySet, !overrides.isEmpty {
                let sequence = ListFormatter.localizedString(byJoining: (0..<item.sets).map {
                    (overrides[$0] ?? reps).formatted()
                })
                parts.append(String(localized: "Reps by set: \(sequence)"))
            } else {
                parts.append("\(item.sets) × \(reps)")
            }
        case .seconds(let seconds):
            let time = ActiveWorkoutView.clock(TimeInterval(seconds))
            parts.append(unlimited ? time : "\(item.sets) × \(time)")
        }
        if let overrides = item.weightBySet, !overrides.isEmpty {
            if unlimited {
                parts.append(String(localized: "Weight varies by round"))
            } else {
                let sequence = ListFormatter.localizedString(byJoining: (0..<item.sets).map {
                    (overrides[$0] ?? item.weight).map(WeightFinder.number) ?? "—"
                })
                parts.append(String(localized: "Weight by set: \(sequence) \(units.weightUnit)"))
            }
        } else if let weight = item.weight {
            parts.append("\(WeightFinder.number(weight)) \(units.weightUnit)")
        }
        if exercise?.kind == .cardio, let zone = item.targetHeartRateZone {
            parts.append(String(localized: "Zone \(zone)"))
        }
        if WattTarget.machine(for: item.exerciseID) != nil, let target = item.wattTarget { parts.append(target.text) }
        if group == nil && item.restSeconds > 0 {
            parts.append(String(localized: "\(item.restSeconds) s rest"))
        }
        return parts.joined(separator: " · ")
    }
}

/// One exercise's settings in a sheet: sets, reps or time, weight (with the weight finder), rest,
/// superset, section; duplicate or remove.
struct CustomItemSheet: View {
    @Binding var workout: CustomWorkout
    let originalItem: CustomItem
    let units: UnitSystem
    let locationID: String
    @State private var replacing = false

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    private let library = ExerciseLibrary.bundled

    private var item: Binding<CustomItem> { $workout.itemBinding(for: originalItem) }
    private var exercise: Exercise? { library.exercise(id: item.wrappedValue.exerciseID) }
    private var equipment: Set<Equipment> { training.profile.equipmentLocation(locationID)?.equipment ?? [] }
    private var inSuperset: Bool {
        workout.superset(containing: originalItem.id) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !inSuperset {
                        Stepper("Sets: \(item.wrappedValue.sets)", value: item.sets, in: CustomItem.setRange)
                    }
                    switch item.wrappedValue.goal {
                    case .reps(let reps):
                        Stepper("Reps: \(reps)", value: Binding(get: { reps }, set: { item.wrappedValue.goal = .reps($0) }),
                                in: CustomItem.repRange)
                    case .seconds(let seconds):
                        ExerciseDurationEditor(duration: Binding(
                            get: { seconds }, set: { item.wrappedValue.goal = .seconds($0) }
                        ))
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
                    if !inSuperset {
                        DurationPicker("Rest", seconds: item.restSeconds, steps: .rest)
                    }
                }
                CustomItemSetTargets(item: item, exercise: exercise, units: units)
                if exercise?.kind == .cardio { CustomItemEffortSection(item: item, inSuperset: inSuperset) }
                Section {
                    Button("Replace exercise", systemImage: "arrow.left.arrow.right") { replacing = true }
                        .disabled(training.profile.equipmentLocation(locationID) == nil)
                    Picker("Part", selection: Binding(
                        get: { item.wrappedValue.resolvedSection },
                        set: { section in
                            workout.moveExercise(originalItem.id, to: section)
                            dismiss()
                        })) {
                        ForEach(WorkoutSection.ordered) { Text($0.shortTitle).tag($0) }
                    }
                }
                if let exercise {
                    Section {
                        NavigationLink {
                            ExerciseDetailView(exercise: exercise, ownedEquipment: equipment)
                                .environment(\.exerciseLocationID, locationID)
                        } label: {
                            Label("How to do it", systemImage: "info.circle")
                        }
                    }
                }
                Section {
                    Button("Remove from workout", systemImage: "trash", role: .destructive) {
                        workout.removeExercises([originalItem.id])
                        dismiss()
                    }
                }
            }
            .navigationTitle(exercise?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $replacing) {
                ExercisePicker(equipmentLocationID: locationID, replacing: item.wrappedValue,
                               replacingInSuperset: inSuperset) { updated in
                    if workout.replaceExercise(originalItem.id, with: updated) { replacing = false }
                }
            }
            // A weight saved in the weight finder fills in here.
            .onChange(of: training.profile.workingWeights[item.wrappedValue.exerciseID]) { _, found in
                if let found { item.wrappedValue.weight = found }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension Binding where Value == CustomWorkout {
    /// SwiftUI may still read or write a control while its sheet is being dismissed.
    func itemBinding(for original: CustomItem) -> Binding<CustomItem> {
        Binding<CustomItem> {
            wrappedValue.items.first { $0.id == original.id } ?? original
        } set: { value in
            guard let index = wrappedValue.items.firstIndex(where: { $0.id == original.id }) else { return }
            wrappedValue.items[index] = value
        }
    }
}

/// A saved custom workout opens straight into editing. Save keeps the changes, Cancel leaves without them, and
/// Start, favorite, duplicate, delete and the plans it's part of are on the same screen.
struct CustomWorkoutDetailView: View {
    let workout: CustomWorkout
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        CustomWorkoutEditor(workout: training.data.customWorkouts.first { $0.id == workout.id } ?? workout,
                            opensInPlace: true)
    }
}

struct CustomItemEffortSection: View {
    @Binding var item: CustomItem
    var inSuperset = false

    private var supersetRPE: Int? {
        if let effort = item.supersetEffort { return effort.rpe }
        let first = item.targetRPEBySet?[0]
        let targets = (0..<item.sets).map { item.targetRPEBySet?[$0] }
        return targets.allSatisfy { $0 == first } ? first : TargetRPEPicker.varyingEffort
    }

    var body: some View {
        Section("Target effort") {
            if let machine = WattTarget.machine(for: item.exerciseID) { WattTargetFields(target: $item.wattTarget, machine: machine) }
            HeartRateZonePicker(zone: $item.targetHeartRateZone)
            if inSuperset {
                TargetRPEPicker(title: "Target RPE", value: Binding(
                    get: { supersetRPE },
                    set: {
                        guard $0 != TargetRPEPicker.varyingEffort else { return }
                        item.supersetEffort = $0.map(CustomItem.SupersetEffort.rpe) ?? .any
                    }
                ))
            } else {
                ForEach(0..<item.sets, id: \.self) { set in
                    TargetRPEPicker(title: "Set \(set + 1) RPE", value: Binding(
                        get: { item.targetRPEBySet?[set] },
                        set: { value in
                            var targets = item.targetRPEBySet ?? [:]
                            targets[set] = value
                            item.targetRPEBySet = targets.isEmpty ? nil : targets
                        }
                    ))
                }
            }
        }
    }
}

struct CustomItemSetTargets: View {
    @Binding var item: CustomItem
    let exercise: Exercise?
    let units: UnitSystem

    var body: some View {
        if item.sets > 1 || item.weightBySet?.isEmpty == false || item.repsBySet?.isEmpty == false,
           item.target.prescribedReps != nil || exercise?.isWeighted == true {
            DisclosureGroup("Set-by-set targets") {
                ForEach(0..<item.sets, id: \.self) { index in
                    Text("Set \(index + 1)").font(.subheadline.weight(.semibold))
                    if let reps = item.target.prescribedReps {
                        let value = Binding(get: { item.repsBySet?[index] ?? reps },
                                            set: { item.repsBySet = (item.repsBySet ?? [:]).merging([index: $0]) { _, new in new } })
                        Stepper("Reps: \(value.wrappedValue)", value: value, in: CustomItem.repRange)
                    }
                    if exercise?.isWeighted == true {
                        let value = Binding(get: { item.weightBySet?[index] ?? item.weight ?? 0 },
                                            set: { item.weightBySet = (item.weightBySet ?? [:]).merging([index: $0]) { _, new in new } })
                        Stepper("Weight: \(WeightFinder.number(value.wrappedValue)) \(units.weightUnit)",
                                value: value, in: 0...1000, step: units.weightIncrement)
                    }
                    if item.repsBySet?[index] != nil || item.weightBySet?[index] != nil {
                        Button("Use default targets for set \(index + 1)") {
                            item.repsBySet?[index] = nil
                            item.weightBySet?[index] = nil
                        }
                    }
                }
            }
        }
    }
}

/// An optional planned effort for a single set or interval.
struct TargetRPEPicker: View {
    static let varyingEffort = 0

    let title: LocalizedStringKey
    @Binding var value: Int?

    var body: some View {
        Picker(title, selection: $value) {
            Text("Any effort").tag(nil as Int?)
            if value == Self.varyingEffort {
                Text("Varies by round").tag(Optional(Self.varyingEffort))
            }
            ForEach(PlannedSet.rpeRange, id: \.self) { effort in
                Text("\(effort) / 10").tag(Optional(effort))
            }
        }
    }
}
