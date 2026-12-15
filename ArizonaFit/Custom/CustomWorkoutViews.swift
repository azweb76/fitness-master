import SwiftUI

/// Build or edit a workout: name, exercises from the library, and sets / reps or time / rest for each.
struct CustomWorkoutEditor: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss

    @State private var workout: CustomWorkout
    @State private var pickingExercise = false
    @FocusState private var nameFocused: Bool
    private let isNew: Bool
    private let library = ExerciseLibrary.bundled

    init(workout: CustomWorkout? = nil) {
        _workout = State(initialValue: workout ?? CustomWorkout(name: "", items: []))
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

                Section {
                    ForEach($workout.items) { $item in
                        let isLast = item.id == workout.items.last?.id
                        let group = workout.supersetGroups[workout.items.firstIndex { $0.id == item.id } ?? 0]
                        CustomItemEditor(item: $item, exercise: library.exercise(id: item.exerciseID),
                                         units: training.profile.units, canLink: !isLast, supersetGroup: group)
                    }
                    .onDelete { workout.items.remove(atOffsets: $0) }
                    .onMove { workout.items.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add exercise", systemImage: "plus.circle.fill") {
                        nameFocused = false
                        pickingExercise = true
                    }
                } header: {
                    Text("Exercises")
                } footer: {
                    if !workout.items.isEmpty {
                        Text("Turn on “Superset with next” to do two or more exercises back to back, resting only after each round. About \(Int((WorkoutEstimate.seconds(for: workout.plan) / 60).rounded())) min · \(Plural.count(workout.plan.totalSets, "set"))")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "New workout" : "Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        training.saveCustom(workout)
                        dismiss()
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
            .sheet(isPresented: $pickingExercise) {
                ExercisePicker(equipment: training.profile.equipment) { exercise in
                    workout.items.append(CustomItem(exercise: exercise))
                }
            }
        }
    }
}

/// One exercise's settings inside the editor.
private struct CustomItemEditor: View {
    @Binding var item: CustomItem
    let exercise: Exercise?
    let units: UnitSystem
    let canLink: Bool
    let supersetGroup: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            HStack {
                Label(exercise?.name ?? item.exerciseID, systemImage: exercise?.symbol ?? "figure.mixed.cardio")
                    .font(.headline)
                    .symbolRenderingMode(.hierarchical)
                ExerciseInfoButton(exercise: exercise)
                Spacer()
                if let supersetGroup {
                    Text("Superset \(supersetGroup)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DesignTokens.accent)
                }
            }
            Stepper("Sets: \(item.sets)", value: $item.sets, in: CustomItem.setRange)
            switch item.goal {
            case .reps(let reps):
                Stepper("Reps: \(reps)", value: Binding(get: { reps }, set: { item.goal = .reps($0) }),
                        in: CustomItem.repRange)
            case .seconds(let seconds):
                Stepper("Time: \(ActiveWorkoutView.clock(TimeInterval(seconds)))",
                        value: Binding(get: { seconds }, set: { item.goal = .seconds($0) }),
                        in: CustomItem.secondsRange, step: seconds >= 120 ? 60 : 5)
            }
            if exercise?.isWeighted == true {
                Stepper("Weight: \(item.weight.map { Self.number($0) + " " + units.weightUnit } ?? "—")",
                        value: Binding(get: { item.weight ?? 0 }, set: { item.weight = $0 > 0 ? $0 : nil }),
                        in: 0...1000, step: units.weightIncrement)
            }
            Stepper(item.isSupersetWithNext && canLink ? "Rest: none (superset)" : "Rest: \(item.restSeconds) s",
                    value: $item.restSeconds, in: CustomItem.restRange, step: 15)
                .disabled(item.isSupersetWithNext && canLink)
            if canLink {
                Toggle("Superset with next", isOn: Binding(
                    get: { item.isSupersetWithNext },
                    set: { item.supersetWithNext = $0 }))
            }
        }
        .padding(.vertical, DesignTokens.spaceXXS)
    }

    static func number(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.1f", value)
    }
}

/// Pick an exercise from the library (what your equipment allows first).
struct ExercisePicker: View {
    let equipment: Set<Equipment>
    let onPick: (Exercise) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    private let library = ExerciseLibrary.bundled

    private var matches: [Exercise] {
        guard !search.isEmpty else { return library.exercises }
        return library.exercises.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var unavailable: [Exercise] {
        matches.filter { !$0.isAvailable(with: equipment) }.sorted { $0.name < $1.name }
    }

    private func pickRow(_ exercise: Exercise) -> some View {
        HStack {
            Button {
                onPick(exercise)
                dismiss()
            } label: {
                ExerciseRow(exercise: exercise).foregroundStyle(.primary)
            }
            Spacer()
            ExerciseInfoButton(exercise: exercise)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(EquipmentGroup.allCases, id: \.self) { group in
                    let items = matches.filter { EquipmentGroup($0) == group && $0.isAvailable(with: equipment) }
                    if !items.isEmpty {
                        Section(group.title) {
                            ForEach(items) { pickRow($0) }
                        }
                    }
                }
                if !unavailable.isEmpty {
                    Section {
                        ForEach(unavailable) { pickRow($0) }
                    } header: {
                        Text("Needs other equipment")
                    } footer: {
                        Text("Add equipment you own in Settings → Training.")
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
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

    var body: some View {
        SessionDetailView(plan: current.plan, isDone: false) { app.start(quick: current.plan, skipPreview: true) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Edit", systemImage: "pencil") { editing = true }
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
