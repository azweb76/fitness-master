import SwiftUI
import WatchKit

/// Runs a workout on the wrist with the same engine as the phone.
/// Digital Crown sets reps; a haptic marks the end of each rest.
struct WatchWorkoutView: View {
    let option: WatchWorkoutOption
    let units: UnitSystem
    /// The finished workout, or nil if nothing was done.
    let onClose: (CompletedWorkout?) -> Void

    @State private var engine: WorkoutEngine
    @State private var reps: Double = 0
    @State private var confirmEnd = false
    @StateObject private var health = WatchHealthSession()
    private let library = ExerciseLibrary.bundled

    init(option: WatchWorkoutOption, units: UnitSystem, onClose: @escaping (CompletedWorkout?) -> Void) {
        self.option = option
        self.units = units
        self.onClose = onClose
        _engine = State(initialValue: WorkoutEngine(plan: option.plan))
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                content(now: context.date)
                    .onChange(of: context.date) { _, now in tick(now) }
            }
            .navigationTitle(option.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("End") { confirmEnd = true }
                }
            }
        }
        .task {
            let now = Date()
            engine.start(at: now)
            prepareReps()
            await health.start(kind: option.kind, at: now)
        }
        .confirmationDialog("End workout?", isPresented: $confirmEnd) {
            Button("End and save") { endEarly() }
            Button("Keep going", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        switch engine.phase {
        case .notStarted:
            ProgressView()
        case .working(let position, _):
            working(position, now: now)
        case .resting(let next, _, let kind):
            resting(next, kind: kind, now: now)
        case .finished(let summary):
            finished(summary)
        }
    }

    private func working(_ position: WorkoutPosition, now: Date) -> some View {
        let block = engine.plan.blocks[position.block]
        let target = block.sets[position.set].target
        return ScrollView {
            VStack(spacing: 6) {
                Text(name(block.exerciseID)).font(.headline).multilineTextAlignment(.center)
                Text("Set \(position.set + 1) of \(block.sets.count)").font(.footnote).foregroundStyle(.secondary)
                if target.timeLimitSeconds != nil || target == .maxDuration {
                    Text(Self.clock(engine.remainingSeconds(at: now) ?? engine.elapsedSeconds(at: now) ?? 0))
                        .font(.system(.title, design: .rounded).monospacedDigit())
                }
                if needsReps(target) {
                    Text("\(Int(reps)) reps")
                        .font(.system(.title2, design: .rounded).monospacedDigit())
                        .focusable()
                        .digitalCrownRotation($reps, from: 0, through: 200, by: 1, sensitivity: .medium)
                }
                heartRate
                Button(primaryLabel(target)) { complete(target) }
                    .buttonStyle(.borderedProminent)
                Button("Skip set") { engine.skipSet(at: Date()); prepareReps() }
                    .font(.footnote)
            }
        }
    }

    private func resting(_ next: WorkoutPosition, kind: Recovery.Kind, now: Date) -> some View {
        VStack(spacing: 6) {
            Text(kind == .walk ? "Walk" : "Rest").font(.headline)
            Text(Self.clock(engine.remainingSeconds(at: now) ?? 0))
                .font(.system(.largeTitle, design: .rounded).monospacedDigit())
            Text("Next: \(name(engine.plan.blocks[next.block].exerciseID))")
                .font(.footnote).foregroundStyle(.secondary)
            heartRate
            Button("Skip rest") { engine.skipRest(at: Date()); WKInterfaceDevice.current().play(.start) }
        }
    }

    private func finished(_ summary: WorkoutSummary) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
            Text("\(summary.activeSeconds / 60) min · \(summary.completedSets) sets").font(.headline)
            Button("Done") { close() }.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var heartRate: some View {
        if let bpm = health.heartRate {
            Label("\(Int(bpm))", systemImage: "heart.fill")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.red)
        }
    }

    // MARK: Actions

    private func tick(_ now: Date) {
        let wasResting = { if case .resting = engine.phase { return true } else { return false } }()
        let wasFinished = engine.isFinished
        engine.tick(now: now)
        if wasResting, case .working = engine.phase {
            WKInterfaceDevice.current().play(.start)   // rest is over
            prepareReps()
        }
        if !wasFinished, engine.isFinished { WKInterfaceDevice.current().play(.success) }
    }

    private func complete(_ target: SetTarget) {
        var result = SetResult()
        if needsReps(target) { result.reps = Int(reps) }
        if let position = engine.currentPosition {
            result.weight = engine.plan.blocks[position.block].sets[position.set].weight
        }
        engine.completeSet(result, at: Date())
        if engine.isFinished { WKInterfaceDevice.current().play(.success) }
        prepareReps()
    }

    private func endEarly() {
        engine.end(at: Date())
        close()
    }

    private func close() {
        guard let summary = engine.summary else { onClose(nil); return }
        let done = summary.completedSets > 0
        Task {
            await health.end(at: summary.endedAt, save: done)
            onClose(done ? CompletedWorkout(programSessionID: option.programSessionID, kind: option.kind,
                                            title: engine.plan.title, summary: summary, log: engine.log) : nil)
        }
    }

    private func prepareReps() {
        guard let set = engine.currentSet else { return }
        if case .reps(let count) = set.target { reps = Double(count) } else { reps = 0 }
    }

    // MARK: Formatting

    private func name(_ id: String) -> String { library.exercise(id: id)?.name ?? id }

    private func needsReps(_ target: SetTarget) -> Bool {
        switch target {
        case .reps, .maxReps, .repsInTime: return true
        case .duration, .maxDuration: return false
        }
    }

    private func primaryLabel(_ target: SetTarget) -> String {
        switch target {
        case .reps, .maxReps: return "Done set"
        case .repsInTime: return "Save reps"
        case .duration: return "End early"
        case .maxDuration: return "Stop"
        }
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
