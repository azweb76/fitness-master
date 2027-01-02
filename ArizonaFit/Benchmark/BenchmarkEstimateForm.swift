import SwiftUI

struct BenchmarkEstimateForm: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let profile: TrainingProfile
    var onSave: (() -> Void)?

    @State private var pushUps = ""
    @State private var plank = ""
    @State private var squats = ""
    @State private var distance = ""

    var body: some View {
        let pushCount = Int(pushUps)
        let plankSeconds = Int(plank)
        let squatCount = Int(squats)
        let distanceValue = Double(distance.replacingOccurrences(of: locale.decimalSeparator ?? ".", with: "."))
        let meters = distanceValue.map { profile.units.meters(fromDisplay: $0) }

        Form {
            Section {
                SteppedTextField(title: "Push-ups (reps)", text: $pushUps, range: 0...500, start: 10)
                SteppedTextField(title: "Plank hold (seconds)", text: $plank, step: 5, range: 0...3_600, start: 30)
                SteppedTextField(title: "Squats in 60 seconds (reps)", text: $squats, range: 0...200, start: 20)
                SteppedTextField(title: "12-minute run/walk (\(profile.units.distanceUnit))", text: $distance,
                                 step: 0.1, range: 0...10, start: 1, fractionDigits: 2)
            } footer: {
                Text("Use your best guess for each exercise. Enter 0 if you can’t do it. These estimates personalize your first training block.")
            }

            if let pushCount, pushCount >= 0,
               let plankSeconds, plankSeconds >= 0,
               let squatCount, squatCount >= 0,
               let meters, meters.isFinite, meters >= 0,
               training.canSetBenchmarkEstimate {
                Button("Build my plan") {
                    if training.setBenchmarkEstimate(pushUps: pushCount, plankSeconds: plankSeconds,
                                                     squatsIn60: squatCount, runWalkMeters: meters,
                                                     profile: profile, goalMinutes: app.dailyGoalMinutes) {
                        if let onSave {
                            onSave()
                        } else {
                            dismiss()
                        }
                    }
                }
            } else {
                Button("Build my plan") {}.disabled(true)
            }
        }
        .navigationTitle("Estimate your fitness")
    }
}
