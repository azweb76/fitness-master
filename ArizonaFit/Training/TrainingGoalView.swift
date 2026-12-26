import SwiftUI

struct PlansView: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.calendar) private var calendar
    @State private var creatingAIDraft = false
    @State private var pendingDeletion: ListDeletion<CustomTrainingPlan>?
    @State private var deleteFailed = false

    var body: some View {
        List {
            CustomTrainingPlansSection { plan in
                pendingDeletion = .init(item: plan, name: plan.name, generation: training.generation)
            }
        }
        .navigationTitle("Plans")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Create with AI", systemImage: "sparkles") { creatingAIDraft = true }
                    .labelStyle(.iconOnly)
            }
        }
        .sheet(isPresented: $creatingAIDraft) { AITrainingDraftView(mode: .plan) }
        .confirmListDeletion($pendingDeletion, training: training,
                             message: "Upcoming workouts from this plan will leave the calendar. Your saved workouts and training history are kept.") { plan in
            if !training.deleteCustomTrainingPlan(plan, calendar: calendar) { deleteFailed = true }
        }
        .alert("Couldn’t delete the plan", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(training.saveError ?? String(localized: "Reopen the plan and try again."))
        }
    }
}

struct TrainingPlanDurationPicker: View {
    @Binding var duration: TrainingPlanDuration

    var body: some View {
        Picker("Plan duration", selection: Binding(
            get: { duration != .ongoing },
            set: { fixed in duration = fixed ? .days(28) : .ongoing }
        )) {
            Text("Ongoing").tag(false)
            Text("Fixed").tag(true)
        }
        if duration != .ongoing {
            LabeledContent("Days") {
                TextField("Days", text: Binding(
                    get: {
                        let days = duration.dayCount ?? 28
                        return days == 0 ? "" : days.formatted(.number.grouping(.never))
                    },
                    set: { text in
                        let digits = text.compactMap { $0.wholeNumberValue.map(String.init) }.joined()
                        duration = .days(Int(digits) ?? 0)
                    }
                ))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
            }
        }
    }
}
