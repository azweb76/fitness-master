import SwiftUI

struct CustomTrainingPlansSection: View {
    @EnvironmentObject private var training: TrainingStore
    let onDelete: (CustomTrainingPlan) -> Void

    var body: some View {
        Section {
            ForEach(training.data.customTrainingPlans.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { plan in
                NavigationLink {
                    CustomTrainingPlanEditor(plan: plan)
                } label: {
                    if training.data.isPlanRunning(plan) {
                        LabeledContent(plan.name, value: String(localized: "Running"))
                    } else {
                        Text(plan.name)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Delete", role: .destructive) {
                        onDelete(plan)
                    }
                }
            }
            NavigationLink {
                CustomTrainingPlanEditor()
            } label: {
                Label("New plan", systemImage: "plus")
            }
        }
    }
}

struct CustomTrainingPlanEditor: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CustomTrainingPlan
    @State private var confirmingStop = false
    @State private var confirmingDelete = false
    @State private var deleteFailed = false
    @State private var saveFailed = false

    private let original: CustomTrainingPlan?
    private let stagedWorkouts: [CustomWorkout]?
    private let onSaveDraft: ((CustomTrainingPlan) -> Void)?

    init(plan: CustomTrainingPlan? = nil, stagedWorkouts: [CustomWorkout]? = nil,
         onSaveDraft: ((CustomTrainingPlan) -> Void)? = nil) {
        original = plan
        self.stagedWorkouts = stagedWorkouts
        self.onSaveDraft = onSaveDraft
        _draft = State(initialValue: plan ?? CustomTrainingPlan())
    }

    private var workouts: [CustomWorkout] { stagedWorkouts ?? training.data.customWorkouts }
    private var isRunning: Bool { original.map { training.data.isPlanRunning($0, calendar: calendar) } ?? false }
    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !draft.trainingDays.isEmpty
            && (draft.duration.dayCount.map { $0 > 0 } ?? true)
    }

    var body: some View {
        Form {
            Section {
                TextField("Plan name", text: $draft.name)
                    .textInputAutocapitalization(.words)
                TrainingPlanDurationPicker(duration: $draft.duration)
            } footer: {
                if draft.duration != .ongoing {
                    Text("The duration counts calendar days while the plan is running.")
                }
            }
            Section {
                ForEach((0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }, id: \.self) { day in
                    let assignments = draft.weekdays[day, default: []]
                    NavigationLink {
                        PlanWeekdayEditor(day: calendar.weekdaySymbols[day - 1], assignments: Binding(
                            get: { draft.weekdays[day, default: []] },
                            set: { draft.weekdays[day] = $0 }
                        ), stagedWorkouts: stagedWorkouts)
                    } label: {
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                            Text(calendar.weekdaySymbols[day - 1])
                            Text(assignments.isEmpty ? String(localized: "Rest day") : ListFormatter.localizedString(
                                byJoining: assignments.map { $0.workout(in: workouts)?.title ?? String(localized: "Deleted workout") }
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Weekday rotation")
            } footer: {
                Text("Each weekday schedules one workout. The next week uses the next workout in that weekday’s list.")
            }
            if !draft.trainingDays.isEmpty {
                PlannedMuscleMap(workload: PlannedMuscleWorkload(plan: draft, workouts: workouts), period: .weeklyRotation)
            }
            Section {
                Button("Save plan") { save(activate: false) }.disabled(!canSave)
                if onSaveDraft == nil {
                    if isRunning {
                        Button("Stop plan") { confirmingStop = true }
                    } else {
                        Button("Start plan") { save(activate: true) }.disabled(!canSave)
                    }
                }
            } footer: {
                if isRunning {
                    Text("Saving updates upcoming workouts. Other plans can keep running alongside this one.")
                }
            }
            if original != nil, onSaveDraft == nil {
                Section {
                    Button("Delete plan", role: .destructive) { confirmingDelete = true }
                }
            }
        }
        .navigationTitle(original == nil ? "New plan" : "Edit plan")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Stop this plan?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop plan") { stop() }
        } message: {
            Text("Upcoming workouts from this plan will leave the calendar. Starting it again resumes its rotation.")
        }
        .confirmationDialog("Delete this plan?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete plan", role: .destructive) { deletePlan() }
        } message: {
            Text("Upcoming workouts from this plan will leave the calendar. Your saved workouts and training history are kept.")
        }
        .alert("Couldn’t save the plan", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(training.saveError ?? String(localized: "Check that at least one workout falls within the plan’s duration. If you edited the plan on another device, reopen it and try again."))
        }
        .alert("Couldn’t delete the plan", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(training.saveError ?? String(localized: "Reopen the plan and try again."))
        }
    }

    private func deletePlan() {
        guard let original else { return }
        if training.deleteCustomTrainingPlan(original, calendar: calendar) {
            dismiss()
        } else {
            deleteFailed = true
        }
    }

    private func stop() {
        guard let original else { return }
        if training.saveCustomTrainingPlan(original, replacing: original, activate: false, stop: true, calendar: calendar) {
            dismiss()
        } else {
            saveFailed = true
        }
    }

    private func save(activate: Bool) {
        if let onSaveDraft {
            onSaveDraft(draft)
            dismiss()
            return
        }
        if training.saveCustomTrainingPlan(draft, replacing: original, activate: activate, calendar: calendar) {
            dismiss()
        } else {
            saveFailed = true
        }
    }
}

private struct PlanWeekdayEditor: View {
    @EnvironmentObject private var training: TrainingStore
    let day: String
    @Binding var assignments: [CustomTrainingPlan.Assignment]
    var stagedWorkouts: [CustomWorkout]? = nil
    @State private var adding = false

    var body: some View {
        List {
            Section("Workout order") {
                ForEach($assignments) { $assignment in
                    NavigationLink {
                        PlanAssignmentEditor(assignment: $assignment, stagedWorkouts: stagedWorkouts)
                    } label: {
                        Text(assignment.workout(in: stagedWorkouts ?? training.data.customWorkouts)?.title ?? String(localized: "Deleted workout"))
                    }
                }
                .onDelete { assignments.remove(atOffsets: $0) }
                .onMove { assignments.move(fromOffsets: $0, toOffset: $1) }
            }
            Button("Add workout", systemImage: "plus") { adding = true }
        }
        .navigationTitle(day)
        .toolbar { EditButton() }
        .sheet(isPresented: $adding) {
            PlanWorkoutPicker(stagedWorkouts: stagedWorkouts) { assignments.append($0) }
        }
    }
}

private struct PlanWorkoutPicker: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var creatingWorkout = false
    var stagedWorkouts: [CustomWorkout]? = nil
    let select: (CustomTrainingPlan.Assignment) -> Void

    var body: some View {
        let workouts = (stagedWorkouts ?? training.data.customWorkouts).filter {
            search.isEmpty || $0.name.localizedStandardContains(search)
        }
        NavigationStack {
            List(workouts) { workout in
                Button {
                    let exercises = workout.items.filter { $0.resolvedSection == .main }.map(\.exerciseID)
                    let isCardio = !exercises.isEmpty && exercises.allSatisfy {
                        ExerciseLibrary.bundled.exercise(id: $0)?.kind == .cardio
                    }
                    select(.init(kind: workout.kind ?? (isCardio ? .cardio : .strengthA), source: .customWorkout(workout.id)))
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text(workout.name)
                        Text(training.profile.workoutEquipmentLocation(workout.equipmentLocationID)?.displayName
                             ?? String(localized: "Location unavailable"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .overlay {
                if workouts.isEmpty {
                    if search.isEmpty {
                        ContentUnavailableView("No workouts yet", systemImage: "dumbbell",
                                               description: Text("Create a workout on Train to add it to your plan."))
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
            .navigationTitle("Add workout")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Workout name")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if stagedWorkouts == nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("New workout", systemImage: "plus") { creatingWorkout = true }
                    }
                }
            }
            .sheet(isPresented: $creatingWorkout) { CustomWorkoutEditor() }
        }
    }
}

private struct PlanAssignmentEditor: View {
    @EnvironmentObject private var training: TrainingStore
    @Binding var assignment: CustomTrainingPlan.Assignment
    var stagedWorkouts: [CustomWorkout]? = nil
    @State private var editing: CustomWorkoutEdit?

    var body: some View {
        Form {
            switch assignment.source {
            case .customWorkout(let id):
                if let workout = (stagedWorkouts ?? training.data.customWorkouts).first(where: { $0.id == id }) {
                    if stagedWorkouts == nil {
                        Button("Edit workout", systemImage: "pencil") { editing = CustomWorkoutEdit(workout: workout) }
                    }
                    Section {
                        ForEach(Array(workout.plan.blocks.enumerated()), id: \.offset) { _, block in
                            let row = LabeledContent(ExerciseLibrary.bundled.exercise(id: block.exerciseID)?.name ?? block.exerciseID,
                                                     value: PlanText.effort(block) ?? PlanText.sets(block))
                            if stagedWorkouts == nil {
                                Button { editing = CustomWorkoutEdit(workout: workout, itemID: workout.itemID(for: block)) } label: {
                                    row.contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Edit exercise")
                            } else {
                                ExerciseLink(exerciseID: block.exerciseID) { row }
                                    .environment(\.exerciseLocationID, workout.equipmentLocationID)
                            }
                        }
                    } footer: {
                        if stagedWorkouts == nil { Text("Edits to this workout apply wherever you’ve scheduled it.") }
                    }
                } else {
                    Text("This workout was deleted. Remove it from the rotation or add another workout.")
                        .foregroundStyle(.secondary)
                }
            case .template:
                EmptyView()
            }
        }
        .navigationTitle(assignment.workout(in: stagedWorkouts ?? training.data.customWorkouts)?.title ?? String(localized: "Workout"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { CustomWorkoutEditor(workout: $0.workout, editing: $0.itemID) }
    }

}
