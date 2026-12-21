import SwiftUI

struct RecentWorkoutRow: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    let recent: RecentWorkout

    var body: some View {
        let plan = recent.replay.plan(in: training.profile.units)
        let isBenchmark = recent.workout.kind == .benchmark
        let prepared = isBenchmark ? app.benchmarkPreparation(for: plan) : app.previewPrescription(for: plan)
        let canStart = !isBenchmark || WorkoutRequirements(plan: prepared.plan, profile: training.profile).fitsEquipment
        Button { app.repeatWorkout(recent) } label: {
            HStack {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text(recent.workout.title)
                    Text("\(recent.workout.date.formatted(date: .abbreviated, time: .omitted)) · \(Int(recent.workout.minutes.rounded())) min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if recent.reconstructed {
                        Text("Repeat from logged sets").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(DesignTokens.accent)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.primary)
        .disabled(!canStart)
        .labeledForMovement(training.profile.movementFlags(for: plan))
    }
}
