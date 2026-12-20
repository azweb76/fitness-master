import SwiftUI

struct WorkoutDurationPicker: View {
    let selection: WorkoutDurationSelection?
    let unavailableMinutes: Int?
    let isChallenge: Bool
    let fallback: DailyCoach.Routine?
    let onSelect: (Int?) -> Void
    let onFallback: (DailyCoach.Routine) -> Void

    var body: some View {
        Section {
            Picker("Workout length", selection: Binding(
                get: { unavailableMinutes ?? selection?.selectedMinutes },
                set: onSelect)) {
                    Text("Full workout").tag(nil as Int?)
                    ForEach(WorkoutDurationAdapter.minutes, id: \.self) { minutes in
                        Text("\(minutes.formatted()) min").tag(minutes as Int?)
                    }
                }
            if let unavailableMinutes {
                Label("This workout needs more than \(unavailableMinutes.formatted()) minutes to keep its essential parts.",
                      systemImage: "clock")
                    .foregroundStyle(.secondary)
                if let fallback {
                    Button("Preview \(CoachCopy.title(.routine(fallback)))") { onFallback(fallback) }
                }
            } else if let selection {
                Text(explanation(for: selection.reason)).foregroundStyle(.secondary)
            }
        } footer: {
            if isChallenge && selection?.reason.isShortened == true {
                Text("This shorter workout counts toward your activity. Finishing the full workout is required for challenge credit.")
            }
        }
    }

    private func explanation(for reason: WorkoutDurationSelection.Reason) -> LocalizedStringKey {
        switch reason {
        case .fullFits: "The full workout fits your selected time."
        case .strength: "Fewer sets or exercises. Main movements, warm-up, and cool-down are kept."
        case .cardio: "The main activity is shorter. Warm-up, cool-down, and recovery are kept."
        case .intervals: "The circuit and work-to-rest pattern stay the same."
        }
    }
}
