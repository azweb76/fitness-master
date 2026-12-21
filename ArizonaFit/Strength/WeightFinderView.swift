import SwiftUI

/// The weighted lifts to calibrate: ones in your plan first, then the rest your equipment allows.
struct WeightFinderListView: View {
    @EnvironmentObject private var training: TrainingStore
    private let library = ExerciseLibrary.bundled

    private var planIDs: [String] {
        var seen = Set<String>()
        let ids = (training.data.program?.weeks ?? []).flatMap(\.sessions).flatMap(\.plan.blocks).map(\.exerciseID)
        return ids.filter { seen.insert($0).inserted }
    }

    private var inPlan: [Exercise] {
        planIDs.compactMap { library.exercise(id: $0) }.filter { $0.isWeighted }
    }

    private var others: [Exercise] {
        let planned = Set(planIDs)
        return library.available(with: training.profile.equipment)
            .filter { $0.isWeighted && !planned.contains($0.id) }
            .sorted { $0.name < $1.name }
    }

    var body: some View {
        List {
            Section {
                Text("Do one all-out set at a weight you could lift about 10 times, then two more after short rests. Arizona Fit works out your 1-rep max and the right training weight from your reps.")
                    .foregroundStyle(.secondary)
            }
            if !inPlan.isEmpty {
                Section("In your plan") { ForEach(inPlan) { row($0) } }
            }
            if !others.isEmpty {
                Section("Other lifts") { ForEach(others) { row($0) } }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Find my weights")
    }

    private func row(_ exercise: Exercise) -> some View {
        NavigationLink {
            WeightFinderView(exercise: exercise)
        } label: {
            HStack {
                ExerciseRow(exercise: exercise)
                    .labeledForMovement(training.profile.movementFlags(forExercise: exercise.id))
                Spacer()
                if let weight = training.profile.workingWeights[exercise.id] {
                    Text("\(WeightFinder.number(weight)) \(training.profile.units.weightUnit)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Calibrate one lift: pick a weight, log up to three sets, get the working weight.
struct WeightFinderView: View {
    let exercise: Exercise

    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var weight: Double = 0
    /// Rep times and speeds from the watch for the set being entered.
    @State private var watchTimes: [Double]?
    @State private var watchSpeeds: [Double]?
    /// True when this screen started the watch session (so it stops it on the way out).
    @State private var startedWatch = false
    @State private var reps = 10
    @State private var repsInReserve = 0
    @State private var sets: [WeightFinder.CalibrationSet] = []
    @State private var restEndsAt: Date?
    @State private var saved = false

    static let maxSets = 3
    static let restSeconds: TimeInterval = 90

    private var units: UnitSystem { training.profile.units }

    private var result: WeightFinder.Result? {
        WeightFinder.analyze(weight: weight, sets: sets, increment: units.weightIncrement, unit: units.weightUnit)
    }

    var body: some View {
        Form {
            Section {
                Stepper(value: $weight, in: units.weightIncrement...1000, step: units.weightIncrement) {
                    LabeledContent("Weight", value: "\(WeightFinder.number(weight)) \(units.weightUnit)")
                }
                .disabled(!sets.isEmpty)
            } header: {
                Text("1. Pick a weight")
            } footer: {
                Text("Choose a weight you think you can lift about 10 times with good form.")
            }

            if !sets.isEmpty {
                Section("Your sets") {
                    ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                        VStack(alignment: .leading, spacing: 2) {
                            LabeledContent("Set \(index + 1)",
                                           value: "\(set.reps) reps · \(Self.reserveText(set.repsInReserve ?? 0))")
                            if let timing = Self.timingText(set) {
                                Label(timing, systemImage: "applewatch")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if sets.count < Self.maxSets {
                Section {
                    if let restEndsAt, restEndsAt > Date() {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let left = max(0, Int(restEndsAt.timeIntervalSince(context.date).rounded(.up)))
                            if left > 0 {
                                Label("Rest \(left) s", systemImage: "timer").monospacedDigit()
                            } else {
                                Label("Ready for the next set", systemImage: "checkmark.circle")
                            }
                        }
                    }
                    WatchRepCounter(heartRate: app.heartRate, exerciseID: exercise.id,
                                    usesWatch: training.allowsOwnerServices && app.activeWorkout == nil) { count, times, speeds in
                        reps = count
                        watchTimes = times
                        watchSpeeds = speeds
                    }
                    Stepper(value: $reps, in: 0...30) {
                        LabeledContent("Reps", value: "\(reps)")
                    }
                    Picker("Reps left", selection: $repsInReserve) {
                        Text("0").tag(0)
                        Text("1").tag(1)
                        Text("2").tag(2)
                        Text("3+").tag(3)
                    }
                    .pickerStyle(.segmented)
                    Button("Log set \(sets.count + 1)") { logSet() }
                } header: {
                    if sets.isEmpty {
                        Text("2. Do as many good reps as you can")
                    } else {
                        Text("Same weight again after 90 seconds' rest")
                    }
                } footer: {
                    Text("Reps left: how many more you could have done with good form.")
                }
            }

            if let result {
                Section {
                    LabeledContent("Estimated 1-rep max", value: "\(WeightFinder.number(result.estimatedMax.rounded())) \(units.weightUnit)")
                    LabeledContent("For 8–12 reps", value: "\(WeightFinder.number(result.hypertrophy)) \(units.weightUnit)")
                    LabeledContent("For about 5 reps", value: "\(WeightFinder.number(result.strength)) \(units.weightUnit)")
                    Text(result.explanation)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if saved {
                        Label("Saved", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(DesignTokens.complete)
                    } else {
                        Button("Train at \(WeightFinder.number(result.hypertrophy)) \(units.weightUnit)") {
                            saved = training.updateProfile { $0.workingWeights[exercise.id] = result.hypertrophy }
                        }
                    }
                } header: {
                    Text("Result")
                } footer: {
                    Text("Your workouts start from this weight and adjust each session from your reps and how hard the sets felt.")
                }
            } else if !sets.isEmpty {
                Section {
                    Text("That weight was too light or too heavy to estimate. Change the weight and try again.")
                    Button("Start over", role: .destructive) { startOver() }
                }
            }

            if !sets.isEmpty, result != nil {
                Section {
                    Button("Start over") { startOver() }
                }
            }
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            if startedWatch { app.heartRate.stop() }
        }
        .onAppear {
            // Count reps with the watch: open its session unless a workout already has one.
            if training.allowsOwnerServices, app.activeWorkout == nil, !app.heartRate.isRunning, app.heartRate.source == .appleWatch,
               app.heartRate.countRepsWithWatch,
               RepCountProfile.forExercise(exercise) != nil {
                app.heartRate.start(kind: nil)
                startedWatch = true
            }
            if weight == 0 {
                weight = training.profile.workingWeights[exercise.id]
                    ?? training.log.lastSets(of: exercise.id).compactMap { $0.result?.weight }.max()
                    ?? (units == .imperial ? 20 : 10)
            }
        }
    }

    private func logSet() {
        app.heartRate.endRepSet()
        let speeds = watchSpeeds ?? []
        sets.append(.init(reps: reps, repsInReserve: repsInReserve,
                          velocityLoss: BarSpeed.velocityLoss(speeds),
                          repTimes: (watchTimes?.isEmpty ?? true) ? nil : watchTimes))
        watchTimes = nil
        watchSpeeds = nil
        saved = false
        restEndsAt = sets.count < Self.maxSets ? Date().addingTimeInterval(Self.restSeconds) : nil
    }

    private func startOver() {
        sets = []
        restEndsAt = nil
        saved = false
    }

    /// "2.3 s per rep · slowed 33%" from the watch.
    static func timingText(_ set: WeightFinder.CalibrationSet) -> String? {
        guard let perRep = set.secondsPerRep else { return nil }
        let pace = String(localized: "\(String(format: "%.1f", perRep)) s per rep")
        guard let slowdown = set.slowdown else { return pace }
        return pace + " · " + String(localized: "slowed \(Int((slowdown * 100).rounded()))%")
    }

    static func reserveText(_ value: Int) -> String {
        value >= 3 ? String(localized: "3+ left") : String(localized: "\(value) left")
    }
}

/// Start / finish a set with the watch counting reps live. Hidden when the watch can't count
/// this exercise; shows how to turn it on when Live heart rate isn't set to Apple Watch.
private struct WatchRepCounter: View {
    @ObservedObject var heartRate: LiveHeartRate
    let exerciseID: String
    /// False while a workout is open (it owns the watch session).
    let usesWatch: Bool
    let onFinish: (Int, [Double], [Double]) -> Void

    private var supported: Bool {
        ExerciseLibrary.bundled.exercise(id: exerciseID).map { RepCountProfile.forExercise($0) != nil } ?? false
    }

    var body: some View {
        if usesWatch, supported {
            if heartRate.source != .appleWatch || !heartRate.countRepsWithWatch {
                Label("To count reps and time each one with Apple Watch, set Live heart rate to Apple Watch and turn on rep counting in Settings.",
                      systemImage: "applewatch")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if let counted = heartRate.watchReps {
                HStack {
                    Label("\(counted)", systemImage: "applewatch.radiowaves.left.and.right")
                        .font(.title.monospacedDigit().weight(.semibold))
                        .contentTransition(.numericText())
                    Spacer()
                    Button("Finish set") {
                        onFinish(counted, heartRate.watchRepTimes, heartRate.watchRepSpeeds)
                        heartRate.endRepSet()
                    }
                    .buttonStyle(.borderedProminent)
                }
                if counted == 0 {
                    Text(heartRate.watchRepStatus.map { String(localized: "Watch: \($0)") }
                         ?? String(localized: "Waiting for the watch…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if heartRate.canCountReps(exerciseID: exerciseID) {
                Button {
                    heartRate.beginRepSet(exerciseID: exerciseID)
                } label: {
                    Label("Start set (watch counts reps)", systemImage: "applewatch")
                }
            } else {
                Label(heartRate.status ?? String(localized: "Connecting to Apple Watch…"), systemImage: "applewatch")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
