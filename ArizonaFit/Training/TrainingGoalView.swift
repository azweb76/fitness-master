import SwiftUI

struct PlansView: View {
    @State private var creatingAIDraft = false

    var body: some View {
        List { CustomTrainingPlansSection() }
            .navigationTitle("Plans")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Create with AI", systemImage: "sparkles") { creatingAIDraft = true }
                        .labelStyle(.iconOnly)
                }
            }
            .sheet(isPresented: $creatingAIDraft) { AITrainingDraftView(mode: .plan) }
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
