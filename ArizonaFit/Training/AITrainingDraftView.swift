import SwiftUI
import UIKit

struct AITrainingDraftView: View {
    let mode: AITrainingDraft.Mode

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var request = ""
    @State private var reply = ""
    @State private var selectedLocations: Set<String> = []
    @State private var generation: UUID?
    @State private var copied = false
    @State private var draft: AITrainingDraft?
    @State private var reviewing = false
    @State private var error: String?

    private var locations: [EquipmentLocation] {
        training.profile.equipmentLocations.filter { selectedLocations.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Form {
                requestSection
                replySection
            }
            .navigationTitle(mode == .plan ? "AI Plan Draft" : "AI Workout Draft")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                guard generation == nil else { return }
                generation = training.generation
                selectedLocations = [training.profile.defaultEquipmentLocation.id]
            }
            .onChange(of: request) { copied = false }
            .onChange(of: selectedLocations) { copied = false }
            .navigationDestination(isPresented: $reviewing) {
                if let draft, let generation {
                    AITrainingDraftReview(draft: draft, generation: generation) { dismiss() }
                }
            }
            .alert("Can’t read the draft", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
        }
    }

    private var requestSection: some View {
        Section {
            let prompt: LocalizedStringKey = mode == .plan ? "Describe the plan you want" : "Describe the workout you want"
            TextField(prompt, text: $request, axis: .vertical)
                .lineLimit(3...6)
            if mode == .workout {
                Picker("Location", selection: Binding(
                    get: { locations.first?.id ?? training.profile.defaultEquipmentLocation.id },
                    set: { selectedLocations = [$0] }
                )) {
                    ForEach(training.profile.equipmentLocations) { location in
                        Text(location.displayName).tag(location.id)
                    }
                }
            } else {
                ForEach(training.profile.equipmentLocations) { location in
                    Toggle(location.displayName, isOn: Binding(
                        get: { selectedLocations.contains(location.id) },
                        set: { enabled in
                            if enabled { selectedLocations.insert(location.id) }
                            else { selectedLocations.remove(location.id) }
                        }
                    ))
                }
            }
            Button(copied ? "Prompt copied" : "Copy prompt", systemImage: copied ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = AITrainingDraft.prompt(for: request, mode: mode, locations: locations,
                                                                    profile: training.profile)
                copied = true
            }
            .disabled(training.loadFailed || locations.isEmpty ||
                      request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Request")
        } footer: {
            Text("Paste the prompt into ChatGPT or your preferred AI. The prompt includes the exercise choices for your selected locations.")
        }
    }

    private var replySection: some View {
        Section {
            TextEditor(text: $reply)
                .frame(minHeight: 115)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Paste AI reply")
            Button("Review draft", systemImage: "list.bullet.rectangle") { review() }
                .disabled(locations.isEmpty || reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("AI reply")
        } footer: {
            Text("Paste the whole structured reply here.")
        }
    }

    private func review() {
        guard training.generation == generation else {
            error = String(localized: "The active profile changed. Open a new AI draft for this profile.")
            return
        }
        do {
            draft = try AITrainingDraft.parse(reply, mode: mode, profile: training.profile,
                                              allowedLocationIDs: Set(locations.map(\.id)))
            reviewing = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct AITrainingDraftReview: View {
    @EnvironmentObject private var training: TrainingStore
    @State var draft: AITrainingDraft
    let generation: UUID
    let onSave: () -> Void
    @State private var editingWorkout: CustomWorkout?
    @State private var editingPlan = false
    @State private var saveFailed = false

    var body: some View {
        List {
            if let plan = draft.plan {
                Section("Plan") {
                    LabeledContent("Name", value: plan.name)
                    LabeledContent("Duration", value: plan.duration.dayCount.map { Plural.count($0, "day") }
                                   ?? String(localized: "Ongoing"))
                    ForEach(plan.trainingDays.sorted(), id: \.self) { weekday in
                        let names = plan.weekdays[weekday, default: []].compactMap {
                            $0.savedWorkout(in: draft.workouts)?.name
                        }
                        LabeledContent(Calendar.current.weekdaySymbols[weekday - 1],
                                       value: ListFormatter.localizedString(byJoining: names))
                    }
                    Button("Edit plan", systemImage: "pencil") { editingPlan = true }
                }
            }
            ForEach(draft.workouts) { workout in
                Section {
                    if let location = training.profile.workoutEquipmentLocation(workout.equipmentLocationID) {
                        LabeledContent("Location", value: location.displayName)
                    }
                    ForEach(workout.exerciseBlocks) { block in
                        if let group = block.superset {
                            Label("Superset · \(group.rounds) rounds · \(group.restSeconds) s rest", systemImage: "rectangle.stack")
                                .font(.subheadline)
                        }
                        ForEach(block.items) { item in
                            let name = ExerciseLibrary.bundled.exercise(id: item.exerciseID)?.name ?? item.exerciseID
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                LabeledContent(name, value: "\(item.sets) × \(ActiveWorkoutView.describe(item.target))")
                                if let effort = item.targetRPEBySet, !effort.isEmpty {
                                    let sequence = ListFormatter.localizedString(byJoining:
                                        (0..<item.sets).map { effort[$0]?.formatted() ?? "–" })
                                    Text("Target RPE by set: \(sequence)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Button("Edit workout", systemImage: "pencil") { editingWorkout = workout }
                } header: {
                    Text(workout.name)
                }
            }
        }
        .navigationTitle("Review draft")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(draft.plan == nil ? "Save workout" : "Save plan") {
                    if training.saveAIDraft(draft, for: generation) { onSave() }
                    else { saveFailed = true }
                }
            }
        }
        .sheet(item: $editingWorkout) { workout in
            CustomWorkoutEditor(workout: workout) { updated in
                if let index = draft.workouts.firstIndex(where: { $0.id == updated.id }) {
                    draft.workouts[index] = updated
                }
            }
        }
        .sheet(isPresented: $editingPlan) {
            if let plan = draft.plan {
                NavigationStack {
                    CustomTrainingPlanEditor(plan: plan, stagedWorkouts: draft.workouts) { draft.plan = $0 }
                }
            }
        }
        .alert("Couldn’t save the draft", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(training.saveError ?? String(localized: "Check the workout locations and equipment, and make sure the same profile is still active."))
        }
    }
}
