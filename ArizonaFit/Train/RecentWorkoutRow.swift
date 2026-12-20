import SwiftUI

struct RecentWorkoutRow: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    let recent: RecentWorkout

    var body: some View {
        let plan = recent.replay.plan(in: training.profile.units)
        let prepared = app.easedForSoreSpots(plan).plan
        let canStart = recent.workout.kind != .benchmark || WorkoutRequirements(plan: prepared, profile: training.profile).fitsEquipment
        HStack {
            NavigationLink {
                SessionDetailView(plan: prepared, isDone: false, canStart: canStart) { app.repeatWorkout(recent) }
            } label: {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text(recent.workout.title)
                    Text("\(recent.workout.date.formatted(date: .abbreviated, time: .omitted)) · \(Int(recent.workout.minutes.rounded())) min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if recent.reconstructed {
                        Text("Repeat from logged sets").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Button("Repeat workout", systemImage: "arrow.clockwise") { app.repeatWorkout(recent) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(!canStart)
        }
    }
}
