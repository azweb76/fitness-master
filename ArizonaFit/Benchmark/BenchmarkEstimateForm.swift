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
                TextField("Push-ups (reps)", text: $pushUps).keyboardType(.numberPad)
                TextField("Plank hold (seconds)", text: $plank).keyboardType(.numberPad)
                TextField("Squats in 60 seconds (reps)", text: $squats).keyboardType(.numberPad)
                TextField("12-minute run/walk (\(profile.units.distanceUnit))", text: $distance)
                    .keyboardType(.decimalPad)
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
