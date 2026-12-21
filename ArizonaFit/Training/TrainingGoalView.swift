import SwiftUI

struct TrainingGoalView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @State private var selection: TrainingGoal?
    @State private var preview: TrainingStore.GoalChangePreview?
    @State private var saveFailed = false

    private var selectedGoal: TrainingGoal { selection ?? training.profile.goal }

    var body: some View {
        Form {
            Section {
                LabeledContent("Current goal", value: (training.data.program?.resolvedGoal ?? training.profile.goal).title)
                Picker("Training goal", selection: Binding(
                    get: { selectedGoal },
                    set: { selection = $0 }
                )) {
                    ForEach(TrainingGoal.allCases) { Text($0.title).tag($0) }
                }
            }
            Section {
                Button(training.data.programBenchmark == nil ? "Save goal" : "Preview plan") {
                    guard let proposal = training.previewGoalChange(to: selectedGoal, goalMinutes: app.dailyGoalMinutes) else {
                        saveFailed = true
                        return
                    }
                    if proposal.program != nil {
                        preview = proposal
                    } else {
                        apply(proposal)
                    }
                }
                .disabled(selectedGoal == training.profile.goal || training.loadFailed)
            } footer: {
                if training.data.programBenchmark == nil {
                    Text("Your goal guides the plan built from your benchmark or starting estimates.")
                }
            }
        }
        .navigationTitle("Training goal")
        .onChange(of: training.generation) {
            selection = nil
            preview = nil
        }
        .sheet(item: $preview) { proposal in
            NavigationStack {
                List {
                    Section {
                        LabeledContent("Training goal", value: proposal.goal.title)
                        if let program = proposal.program {
                            LabeledContent("Level", value: program.resolvedLevel.title)
                        }
                    } footer: {
                        if proposal.replacesProgram {
                            Text("Applying starts a new block at week 1 and reschedules upcoming sessions. Your workout and calendar history is kept.")
                        }
                    }
                    if let program = proposal.program {
                        ForEach(program.weeks, id: \.number) { week in
                            Section {
                                ForEach(week.sessions) { session in
                                    NavigationLink {
                                        SessionDetailView(plan: session.plan, isDone: false, isPreview: true) {}
                                    } label: {
                                        LabeledContent(LocalizedStringKey(session.plan.title),
                                            value: "\(max(1, Int((WorkoutEstimate.seconds(for: session.plan) / 60).rounded()))) min")
                                    }
                                }
                            } header: {
                                Text(week.isDeload ? "Week \(week.number) · lighter week" : "Week \(week.number)")
                            }
                        }
                    }
                }
                .navigationTitle("Plan preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { preview = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(proposal.replacesProgram ? "Replace plan" : "Use plan") { apply(proposal) }
                    }
                }
            }
        }
        .alert("Couldn’t apply training goal", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(training.saveError ?? String(localized: "Review your goal selection and generate a fresh preview."))
        }
    }

    private func apply(_ proposal: TrainingStore.GoalChangePreview) {
        preview = nil
        if training.applyGoalChange(proposal, goalMinutes: app.dailyGoalMinutes) {
            selection = nil
        } else {
            saveFailed = true
        }
    }
}
