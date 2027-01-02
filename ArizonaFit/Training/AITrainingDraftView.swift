import SwiftUI
import UIKit
import FoundationModels

struct AITrainingDraftView: View {
    private enum PlanGoal: CaseIterable, Hashable {
        case balanced, muscle, cardio, strength

        var title: LocalizedStringKey {
            switch self {
            case .balanced: "Balanced mix"
            case .muscle: "Build muscle"
            case .cardio: "Improve cardio"
            case .strength: "Build strength"
            }
        }

        var starter: String {
            switch self {
            case .balanced: String(localized: "Draft a balanced plan with strength training and steady cardio on different days.")
            case .muscle: String(localized: "Draft a muscle-building plan with complementary exercises and manageable weekly volume.")
            case .cardio: String(localized: "Draft a cardio plan centered on steady Zone 2 sessions, with activities that fit my equipment.")
            case .strength: String(localized: "Draft a strength plan centered on major lifts, with complementary exercises and enough recovery between sessions.")
            }
        }
    }

    let mode: AITrainingDraft.Mode
    var siriRequest: SiriTrainingDraftRequest? = nil

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var request = ""
    @State private var planGoal: PlanGoal?
    @State private var reply = ""
    @State private var selectedLocations: Set<String> = []
    @State private var generation: UUID?
    @State private var copied = false
    @State private var draft: AITrainingDraft?
    @State private var reviewing = false
    @State private var error: String?
    @State private var generating = false
    @State private var generationAttempt = 0
    @State private var attemptedGeneration: Int?

    private var locations: [EquipmentLocation] {
        training.profile.equipmentLocations.filter { selectedLocations.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let siriRequest {
                    Section {
                        Text(siriRequest.instructions)
                        ForEach(locations) { location in
                            LabeledContent("Equipment location", value: location.displayName)
                        }
                        if generating || attemptedGeneration == nil {
                            ProgressView(mode == .plan ? "Drafting your plan" : "Drafting your workout")
                        } else if draft != nil {
                            Button("Review draft", systemImage: "list.bullet.rectangle") { reviewing = true }
                        } else {
                            Button("Try drafting again", systemImage: "arrow.clockwise") { generationAttempt += 1 }
                        }
                    }
                } else {
                    requestSection
                    replySection
                }
            }
            .navigationTitle(mode == .plan ? "AI Plan Draft" : "AI Workout Draft")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                guard generation == nil else { return }
                generation = siriRequest?.profileGeneration ?? training.generation
                selectedLocations = siriRequest?.locationIDs ?? [training.profile.defaultEquipmentLocation.id]
            }
            .task(id: generationAttempt) {
                guard attemptedGeneration != generationAttempt,
                      let siriRequest, #available(iOS 27.3, *) else { return }
                attemptedGeneration = generationAttempt
                await generate(siriRequest)
            }
            .onChange(of: request) { copied = false }
            .onChange(of: planGoal) { previous, next in
                let oldStarter = previous?.starter ?? ""
                let remainder = request.hasPrefix(oldStarter) ? String(request.dropFirst(oldStarter.count)) : request
                let details = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
                request = [next?.starter ?? "", details].filter { !$0.isEmpty }.joined(separator: "\n\n")
                copied = false
            }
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
            if mode == .plan, siriRequest == nil {
                Picker("Plan goal", selection: $planGoal) {
                    Text("Choose a goal").tag(nil as PlanGoal?)
                    ForEach(PlanGoal.allCases, id: \.self) { goal in
                        Text(goal.title).tag(Optional(goal))
                    }
                }
            }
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

    @available(iOS 27.3, *)
    private func generate(_ request: SiriTrainingDraftRequest) async {
        guard !training.loadFailed, request.profileGeneration == training.generation else {
            error = String(localized: "The active profile changed. Open a new AI draft for this profile.")
            return
        }
        let profile = training.profile
        let locations = profile.equipmentLocations.filter { request.locationIDs.contains($0.id) }
        guard locations.count == request.locationIDs.count, !locations.isEmpty else {
            error = String(localized: "The selected equipment locations changed. Start a new draft.")
            return
        }
        guard SystemLanguageModel.default.isAvailable else {
            error = String(localized: "Apple Intelligence is unavailable. Check it in Settings, then try drafting again.")
            return
        }
        generating = true
        defer { generating = false }
        do {
            let generated = try await DeviceTrainingDraftGenerator().generate(request: request, profile: profile,
                                                                             locations: locations)
            try Task.checkCancellation()
            guard request.profileGeneration == training.generation, profile == training.profile else {
                error = String(localized: "Your profile or equipment changed. Start a new draft.")
                return
            }
            draft = generated
            reviewing = true
        } catch is CancellationError {
        } catch let failure as AITrainingDraft.DraftError {
            DiagnosticLog.shared.record("siri training draft: validation failed")
            error = failure.localizedDescription
        } catch let failure as LanguageModelError {
            let message: LocalizedStringResource
            let reason: String
            switch failure {
            case .contextSizeExceeded:
                reason = "context size"
                message = "The request is too large for Apple Intelligence. Try a shorter request with Siri."
            case .rateLimited, .timeout:
                reason = "rate limit or timeout"
                message = "Apple Intelligence couldn’t finish the draft right now. Try drafting again."
            case .unsupportedLanguageOrLocale:
                reason = "language unavailable"
                message = "Apple Intelligence couldn’t draft in this language. Try a supported language."
            case .guardrailViolation, .refusal:
                reason = "model declined"
                message = "Apple Intelligence declined the request. Try describing the training goal and available time."
            default:
                reason = "model request failed"
                message = "Apple Intelligence couldn’t finish the draft. Try drafting again."
            }
            DiagnosticLog.shared.record("siri training draft: \(reason)")
            error = String(localized: message)
        } catch {
            DiagnosticLog.shared.record("siri training draft: generation failed")
            self.error = String(localized: "Apple Intelligence couldn’t finish the draft. Try drafting again.")
        }
    }

    private func review() {
        guard training.generation == generation else {
            error = String(localized: "The active profile changed. Open a new AI draft for this profile.")
            return
        }
        do {
            let parsed = try AITrainingDraft.parse(reply, mode: mode, profile: training.profile,
                                                   allowedLocationIDs: Set(locations.map(\.id)))
            draft = parsed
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
    @State private var editingWorkout: CustomWorkoutEdit?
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
                                       value: names.joined(separator: " → "))
                    }
                    Button("Edit plan", systemImage: "pencil") { editingPlan = true }
                }
            }
            ForEach(draft.workouts) { workout in
                let location = training.profile.workoutEquipmentLocation(workout.equipmentLocationID)
                Section {
                    if let location {
                        LabeledContent("Location", value: location.displayName)
                    }
                    ForEach(workout.exerciseBlocks) { block in
                        if let group = block.superset {
                            Label("Superset · \(group.rounds) rounds · \(group.restSeconds) s rest", systemImage: "rectangle.stack")
                                .font(.subheadline)
                        }
                        ForEach(block.items) { item in
                            let exercise = ExerciseLibrary.bundled.exercise(id: item.exerciseID)
                            let name = exercise?.name ?? item.exerciseID
                            Button { editingWorkout = CustomWorkoutEdit(workout: workout, itemID: item.id) } label: {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    LabeledContent(name, value: "\(item.sets) × \(ActiveWorkoutView.describe(item.target))")
                                    if ExerciseLibrary.bundled.exercise(id: item.exerciseID)?.kind == .cardio,
                                       let effort = item.targetRPEBySet, !effort.isEmpty {
                                        let sequence = ListFormatter.localizedString(byJoining:
                                            (0..<item.sets).map { effort[$0]?.formatted() ?? "–" })
                                        Text("Target RPE by set: \(sequence)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    if ExerciseLibrary.bundled.exercise(id: item.exerciseID)?.kind == .cardio,
                                       let zone = item.targetHeartRateZone {
                                        Text("Zone \(zone)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if WattTarget.machine(for: item.exerciseID) != nil, let target = item.wattTarget {
                                        Text("Target \(target.text)").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Edit exercise")
                        }
                    }
                    Button("Edit workout", systemImage: "pencil") { editingWorkout = CustomWorkoutEdit(workout: workout) }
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
        .sheet(item: $editingWorkout) { edit in
            CustomWorkoutEditor(workout: edit.workout, editing: edit.itemID) { updated in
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
