import SwiftUI

struct TrainingGoalView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.calendar) private var calendar
    @State private var selection: TrainingGoal?
    @State private var duration: TrainingPlanDuration?
    @State private var daysPerWeek: Int?
    @State private var minutes: Int?
    @State private var preview: TrainingStore.GoalChangePreview?
    @State private var saveFailed = false

    private var selectedGoal: TrainingGoal { selection ?? training.profile.goal }
    private var selectedDuration: TrainingPlanDuration {
        duration ?? (planEnded ? nil : training.profile.planDuration) ?? .ongoing
    }
    private var planEnded: Bool { training.data.planHasEnded(on: Date(), calendar: calendar) }
    private var selectedDays: Int { daysPerWeek ?? training.profile.daysPerWeek }
    private var selectedMinutes: Int { minutes ?? training.profile.planMinutes ?? app.dailyGoalMinutes }

    private var previewTitle: LocalizedStringKey {
        if training.data.programBenchmark == nil { return "Save plan settings" }
        if planEnded { return "Preview next plan" }
        if training.data.program != nil { return "Preview replacement plan" }
        return "Preview plan"
    }

    var body: some View {
        Form {
            Section {
                Picker("Workout focus", selection: Binding(
                    get: { selectedGoal },
                    set: { selection = $0 }
                )) {
                    ForEach(TrainingGoal.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Arizona Fit uses your focus to choose the mix of workouts.")
            }
            Section("Weekly commitment") {
                Stepper(value: Binding(get: { selectedDays }, set: { daysPerWeek = $0 }), in: 3...6) {
                    LabeledContent("Training days per week", value: selectedDays.formatted())
                }
                Picker("Minutes per workout", selection: Binding(get: { selectedMinutes }, set: { minutes = $0 })) {
                    ForEach(AppModel.goalOptions, id: \.self) { Text("\($0) min").tag($0) }
                }
            }
            Section {
                TrainingPlanDurationPicker(duration: Binding(get: { selectedDuration }, set: { duration = $0 }))
            }
            Section {
                Button(previewTitle) {
                    guard let proposal = training.previewPlan(goal: selectedGoal, duration: selectedDuration,
                                                              daysPerWeek: selectedDays, goalMinutes: selectedMinutes) else {
                        saveFailed = true
                        return
                    }
                    if proposal.program != nil {
                        preview = proposal
                    } else {
                        apply(proposal)
                    }
                }
                .disabled(training.loadFailed)
            } footer: {
                if training.data.programBenchmark == nil {
                    Text("Your benchmark or starting estimates help set the difficulty.")
                } else if planEnded {
                    Text("Choose a duration for your next plan. Your workout history is kept.")
                }
            }
        }
        .navigationTitle("Plan setup")
        .onChange(of: training.generation) {
            resetSelections()
            preview = nil
        }
        .sheet(item: $preview) { proposal in
            NavigationStack {
                List {
                    Section {
                        LabeledContent("Workout focus", value: proposal.goal.title)
                        LabeledContent("Training days per week", value: proposal.daysPerWeek.formatted())
                        LabeledContent("Minutes per workout", value: proposal.goalMinutes.formatted())
                        if let duration = proposal.duration {
                            LabeledContent("Plan duration", value: duration.summary(in: calendar))
                        }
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
                            let sessions = week.sessions.filter { proposal.scheduledDays == nil || proposal.scheduledDays?[$0.id] != nil }
                            if !sessions.isEmpty {
                                Section {
                                    ForEach(sessions) { session in
                                        let plan = app.displayProgramPlan(session.plan, kind: session.kind)
                                        let prepared = session.kind == .benchmark ? app.benchmarkPreparation(for: plan)
                                            : app.previewPrescription(for: plan)
                                        NavigationLink {
                                            SessionDetailView(plan: prepared.plan, isDone: false,
                                                              lowImpactChanges: prepared.lowImpactChanges,
                                                              spinalLoadChanges: prepared.spinalLoadChanges)
                                        } label: {
                                            VStack(alignment: .leading) {
                                                LabeledContent(LocalizedStringKey(prepared.plan.title),
                                                    value: "\(max(1, Int((WorkoutEstimate.seconds(for: prepared.plan) / 60).rounded()))) min")
                                                if let day = proposal.scheduledDays?[session.id] {
                                                    Text(day.date(in: calendar), format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                                                        .font(.subheadline).foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                    }
                                } header: {
                                    Text(week.isDeload ? "Week \(week.number) · lighter week" : "Week \(week.number)")
                                }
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
        .alert("Couldn’t save plan settings", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(training.saveError ?? String(localized: "Review the plan settings and choose an end date that includes at least one training day."))
        }
    }

    private func apply(_ proposal: TrainingStore.GoalChangePreview) {
        preview = nil
        if training.applyGoalChange(proposal, goalMinutes: proposal.goalMinutes) {
            resetSelections()
        } else {
            saveFailed = true
        }
    }

    private func resetSelections() {
        selection = nil
        duration = nil
        daysPerWeek = nil
        minutes = nil
    }
}

struct TrainingPlanDurationPicker: View {
    @Environment(\.calendar) private var calendar
    @Binding var duration: TrainingPlanDuration

    var body: some View {
        let today = calendar.startOfDay(for: Date())
        Picker("Plan duration", selection: Binding(
            get: { duration.endDay != nil },
            set: { hasEnd in
                let suggested = calendar.date(byAdding: .weekOfYear, value: 12, to: today) ?? today
                duration = hasEnd ? .endsOn(TrainingDay(suggested, calendar: calendar)) : .ongoing
            }
        )) {
            Text("Ongoing").tag(false)
            Text("Ends on a date").tag(true)
        }
        if let end = duration.endDay {
            DatePicker("End date", selection: Binding(
                get: { end.date(in: calendar) },
                set: { duration = .endsOn(TrainingDay($0, calendar: calendar)) }
            ), in: min(today, end.date(in: calendar))..., displayedComponents: .date)
        }
    }
}

extension TrainingPlanDuration {
    func summary(in calendar: Calendar) -> String {
        switch self {
        case .ongoing: String(localized: "Ongoing")
        case .endsOn(let day): day.date(in: calendar).formatted(date: .abbreviated, time: .omitted)
        }
    }
}
