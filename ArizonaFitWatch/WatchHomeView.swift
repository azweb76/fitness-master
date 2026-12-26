import SwiftUI
import WatchKit

/// Today's goal and streak, the next session from the phone's plan, workouts, and quick log.
struct WatchHomeView: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        NavigationStack {
            List {
                if let today = model.today() {
                    TodayRingRow(today: today)
                }
                if let fasting = model.fasting, fasting.isEnabled {
                    Section("Fasting") { WatchFastingRow(snapshot: fasting) }
                }
                Section {
                    if model.syncStatus == .syncing {
                        ProgressView("Syncing with iPhone…")
                    } else {
                        Button {
                            model.syncFromPhone()
                        } label: {
                            Label("Sync from iPhone", systemImage: "arrow.clockwise")
                        }
                        .disabled(!model.phoneReachable)
                    }
                } footer: {
                    if !model.phoneReachable {
                        Text("Connect to your iPhone to sync workouts and fasting.")
                    } else if model.syncStatus == .failed {
                        Text("Couldn’t sync. Try again.")
                    } else if model.syncStatus == .synced {
                        Text("Synced with iPhone.")
                    }
                }
                let scheduled = model.todaysProgramWorkouts
                if !scheduled.isEmpty {
                    Section("Scheduled today") { ForEach(scheduled) { row($0) } }
                }
                if let quick = model.context?.quick, !quick.isEmpty {
                    Section("Workouts") {
                        ForEach(quick) { row($0) }
                    }
                }
                Section {
                    NavigationLink {
                        WatchQuickLogList()
                    } label: {
                        Label("Log exercise", systemImage: "plus.circle")
                    }
                }
            }
            .navigationTitle("Arizona Fit")
        }
        .fullScreenCover(item: $model.active) { option in
            WatchWorkoutView(option: option, units: model.units, maxHeartRate: model.context?.maxHeartRate) { workout in
                if let workout { model.send(workout) }
                model.active = nil
            }
        }
    }

    private func row(_ option: WatchWorkoutOption) -> some View {
        Button { model.active = option } label: {
            VStack(alignment: .leading, spacing: 2) {
                let flags = option.movementFlags ?? []
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title).font(.headline)
                    Text(option.detail).font(.footnote).foregroundStyle(.secondary)
                }
                .opacity(flags.isEmpty ? 1 : 0.55)
                let applied = option.appliedMovementReplacements ?? []
                if applied.contains(.highImpact) {
                    Text("Low-impact substitutions").font(.caption2).foregroundStyle(.secondary)
                }
                if applied.contains(.spinalLoad) {
                    Text("Low spinal load substitutions").font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(flags.subtracting(applied).labels, id: \.self) { label in
                    Text(label).font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
            }
        }
    }
}

/// Goal ring with minutes and the streak.
private struct TodayRingRow: View {
    let today: WatchToday

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(.blue.opacity(0.25), lineWidth: 6)
                Circle().trim(from: 0, to: today.progress)
                    .stroke(.blue, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if today.progress >= 1 {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.blue)
                }
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Int(today.minutes.rounded())) of \(today.goalMinutes) min").font(.headline.monospacedDigit())
                Label("\(today.streak)-day streak", systemImage: "flame.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Pick an exercise to log without running a workout.
struct WatchQuickLogList: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        List(model.quickLogExercises) { exercise in
            NavigationLink(exercise.name) { WatchQuickLogView(exercise: exercise) }
        }
        .navigationTitle("Log exercise")
    }
}

/// Reps or seconds with the Digital Crown, sets with + and −, then Save.
struct WatchQuickLogView: View {
    let exercise: Exercise
    @EnvironmentObject private var model: WatchModel
    @Environment(\.dismiss) private var dismiss
    @State private var amount: Double
    @State private var sets = 1
    @State private var saved = false

    init(exercise: Exercise) {
        self.exercise = exercise
        _amount = State(initialValue: exercise.metric == .reps ? 10 : 60)
    }

    private var isTimed: Bool { exercise.metric == .duration }

    var body: some View {
        VStack(spacing: 6) {
            Text(isTimed ? WatchWorkoutView.clock(amount) : "\(Int(amount)) reps")
                .font(.system(.title2, design: .rounded).monospacedDigit())
                .focusable()
                .digitalCrownRotation($amount, from: isTimed ? 5 : 1, through: isTimed ? 3600 : 500,
                                      by: isTimed ? 5 : 1, sensitivity: .medium)
            HStack {
                Button { sets = max(1, sets - 1) } label: { Image(systemName: "minus") }
                Text("\(sets) \(sets == 1 ? "set" : "sets")").monospacedDigit()
                Button { sets = min(20, sets + 1) } label: { Image(systemName: "plus") }
            }
            .buttonStyle(.bordered)
            Button(saved ? "Logged" : "Save") { save() }
                .buttonStyle(.borderedProminent)
                .disabled(saved)
        }
        .navigationTitle(exercise.name)
    }

    private func save() {
        let workout = QuickLog.workout(exercise: exercise, sets: sets,
                                       reps: isTimed ? nil : Int(amount), seconds: isTimed ? Int(amount) : nil,
                                       weight: nil, endingAt: Date())
        model.send(workout)
        saved = true
        WKInterfaceDevice.current().play(.success)
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            dismiss()
        }
    }
}
