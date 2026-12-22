import SwiftUI
import WatchKit

/// Runs a workout on the wrist with the same engine as the phone.
/// Digital Crown sets reps; haptics count down the last seconds and mark the end of each rest.
struct WatchWorkoutView: View {
    let option: WatchWorkoutOption
    let units: UnitSystem
    /// The finished workout, or nil if nothing was done.
    let onClose: (CompletedWorkout?) -> Void

    @State private var engine: WorkoutEngine
    @State private var reps: Double = 0
    @State private var confirmEnd = false
    @State private var lastCountdown: Int?
    @StateObject private var health = WatchHealthSession()
    @StateObject private var repTracker = MotionRepTracker()
    /// True once the Crown changed reps in this set: the motion count stops overwriting it.
    @State private var repsAdjusted = false
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    private let library = ExerciseLibrary.bundled

    init(option: WatchWorkoutOption, units: UnitSystem, onClose: @escaping (CompletedWorkout?) -> Void) {
        self.option = option
        self.units = units
        self.onClose = onClose
        _engine = State(initialValue: WorkoutEngine(plan: option.plan))
    }

    /// Run/walk sessions show distance and pace.
    private var isDistanceWorkout: Bool {
        option.kind == .cardio || option.kind == .easy
            || option.plan.blocks.contains { library.exercise(id: $0.exerciseID)?.kind == .cardio && $0.section == .main }
    }

    var body: some View {
        NavigationStack {
            // Always-on (wrist down): update once a second and show a calm, button-free screen.
            TimelineView(.periodic(from: .now, by: isLuminanceReduced ? 1 : 0.5)) { context in
                Group {
                    if isLuminanceReduced, !engine.isFinished {
                        dimmed(now: context.date)
                    } else {
                        content(now: context.date)
                    }
                }
                .onChange(of: context.date) { _, now in tick(now) }
            }
            .onChange(of: countingKey) { _, key in updateCounting(key) }
            .onChange(of: repTracker.count) { _, counted in
                if let counted, counted > 0, !repsAdjusted { reps = Double(counted) }
            }
            .navigationTitle(option.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !engine.isFinished {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("End") { confirmEnd = true }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            togglePause()
                        } label: {
                            Image(systemName: engine.isPaused ? "play.fill" : "pause.fill")
                        }
                        .accessibilityLabel(engine.isPaused ? "Resume" : "Pause")
                    }
                }
            }
        }
        .task {
            let now = Date()
            health.reset()
            engine.start(at: now)
            prepareReps()
            updateCounting(countingKey)
            await health.start(kind: option.kind, at: now)
        }
        .confirmationDialog("End workout?", isPresented: $confirmEnd) {
            Button("End and save") { endEarly() }
            Button("Discard", role: .destructive) { discard() }
            Button("Keep going", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if engine.isPaused {
            paused
        } else {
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
    }

    private var paused: some View {
        VStack(spacing: 8) {
            Image(systemName: "pause.circle.fill").font(.largeTitle).foregroundStyle(.yellow)
            Text("Paused").font(.headline)
            Button("Resume") { togglePause() }.buttonStyle(.borderedProminent)
        }
    }

    private func dimmed(now: Date) -> some View {
        VStack(spacing: 4) {
            if let block = engine.currentBlock {
                Text(name(block.exerciseID)).font(.headline).lineLimit(2).multilineTextAlignment(.center)
            }
            if let remaining = engine.remainingSeconds(at: now) {
                Text(Self.clock(remaining)).font(.system(.title, design: .rounded).monospacedDigit())
            }
            stats
        }
        .foregroundStyle(.secondary)
    }

    private func working(_ position: WorkoutPosition, now: Date) -> some View {
        let block = engine.plan.blocks[position.block]
        let planned = block.sets[position.set]
        let target = planned.target
        return ScrollView {
            VStack(spacing: 6) {
                Text(name(block.exerciseID)).font(.headline).multilineTextAlignment(.center)
                Group {
                    switch engine.intervalProgress {
                    case .minute(let minute, let total)?: Text("Minute \(minute) of \(total)")
                    case .round(let round, let total)?: Text("Round \(round) of \(total)")
                    case .openRound(let round)?: Text("Round \(round)")
                    case nil: Text("Set \(position.set + 1) of \(block.sets.count)")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                if let left = engine.capRemainingSeconds(at: now) {
                    Text("\(Self.clock(left)) left").font(.footnote.monospacedDigit()).foregroundStyle(.orange)
                }
                if let left = engine.windowRemainingSeconds(at: now) {
                    Text("\(Self.clock(left)) left in this minute").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
                if block.supersetGroup != nil, engine.plan.interval == nil {
                    Text(supersetNote(position)).font(.footnote).foregroundStyle(.blue)
                }
                if target.timeLimitSeconds != nil || target == .maxDuration {
                    Text(Self.clock(engine.remainingSeconds(at: now) ?? engine.elapsedSeconds(at: now) ?? 0))
                        .font(.system(.title, design: .rounded).monospacedDigit())
                }
                if let targetRPE = planned.targetRPE {
                    Text("Target RPE \(targetRPE)/10").font(.footnote).foregroundStyle(.secondary)
                }
                if needsReps(target) {
                    Text("\(Int(reps)) reps")
                        .font(.system(.title2, design: .rounded).monospacedDigit())
                        .focusable()
                        .digitalCrownRotation(crownReps, from: 0, through: 200, by: 1, sensitivity: .medium)
                    if repTracker.count != nil {
                        Label(repsAdjusted ? "Your count" : "Counting reps · Crown to fix", systemImage: "waveform.path")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                stats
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
            stats
            HStack {
                Button("+15 s") { engine.adjustRest(by: 15, at: Date()) }
                Button("Skip") { engine.skipRest(at: Date()); WKInterfaceDevice.current().play(.start) }
            }
            .font(.footnote)
        }
    }

    private func finished(_ summary: WorkoutSummary) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
                Text("\(summary.activeSeconds / 60) min · \(Plural.count(summary.completedSets, "set"))").font(.headline)
                VStack(alignment: .leading, spacing: 4) {
                    if let average = health.averageHeartRate {
                        Label("\(Int(average)) bpm average", systemImage: "heart.fill").foregroundStyle(.red)
                    }
                    if health.activeCalories > 0 {
                        Label("\(Int(health.activeCalories)) active cal", systemImage: "flame.fill").foregroundStyle(.orange)
                    }
                    if health.distance > 10 {
                        Label(distanceText(health.distance), systemImage: "figure.run").foregroundStyle(.green)
                        if let pace = paceText(seconds: Double(summary.activeSeconds)) {
                            Label(pace, systemImage: "speedometer").foregroundStyle(.secondary)
                        }
                    }
                }
                .font(.footnote)
                Button("Done") { close() }.buttonStyle(.borderedProminent)
            }
        }
    }

    /// Heart rate, plus distance and pace on run/walk sessions.
    @ViewBuilder
    private var stats: some View {
        HStack(spacing: 10) {
            if let bpm = health.heartRate {
                Label("\(Int(bpm))", systemImage: "heart.fill").foregroundStyle(.red)
            }
            if isDistanceWorkout, health.distance > 0 {
                Text(distanceText(health.distance)).foregroundStyle(.green)
                if let pace = paceText(seconds: activeSeconds(now: Date())) {
                    Text(pace).foregroundStyle(.secondary)
                }
            }
        }
        .font(.footnote.monospacedDigit())
    }

    // MARK: Actions

    private func tick(_ now: Date) {
        let wasResting = { if case .resting = engine.phase { return true } else { return false } }()
        let wasFinished = engine.isFinished
        engine.tick(now: now)
        countdownHaptic(now: now)
        if wasResting, case .working = engine.phase {
            WKInterfaceDevice.current().play(.start)   // rest is over
            prepareReps()
        }
        if !wasFinished, engine.isFinished { WKInterfaceDevice.current().play(.success) }
    }

    /// A light tap on each of the last 3 seconds of a rest or a timed set.
    private func countdownHaptic(now: Date) {
        guard !engine.isPaused, let remaining = engine.remainingSeconds(at: now) else { lastCountdown = nil; return }
        let second = Int(remaining.rounded(.up))
        guard (1...3).contains(second), second != lastCountdown else {
            if second > 3 { lastCountdown = nil }
            return
        }
        lastCountdown = second
        WKInterfaceDevice.current().play(.click)
    }

    private func togglePause() {
        let now = Date()
        if engine.isPaused {
            engine.resume(at: now)
            health.resume()
        } else {
            engine.pause(at: now)
            health.pause()
        }
    }

    private func complete(_ target: SetTarget) {
        var result = SetResult()
        // Nothing detected and nothing entered: fall back to the target, as without counting.
        if repTracker.count == 0, !repsAdjusted, case .reps(let planned) = target { reps = Double(planned) }
        let times = repTracker.repTimes
        let speeds = repTracker.repSpeeds
        let counted = repTracker.stop() ?? 0
        if needsReps(target) {
            result.reps = Int(reps)
            if counted > 0, counted == Int(reps) {
                result.repTimes = times
                if speeds.count == counted { result.repSpeeds = speeds }
            }
        }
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

    private func discard() {
        repTracker.stop()
        Task {
            await health.end(at: Date(), save: false)
            onClose(nil)
        }
    }

    private func close() {
        repTracker.stop()
        guard let summary = engine.summary else { onClose(nil); return }
        let done = summary.completedSets > 0
        Task {
            await health.end(at: summary.endedAt, save: done)
            onClose(done ? CompletedWorkout(programSessionID: option.programSessionID, kind: option.kind,
                                            title: engine.plan.title, summary: summary, log: engine.log,
                                            programCredit: option.programSessionID.map { _ in
                                                (option.programTargets ?? ProgramWorkoutTargets(plan: option.plan)).credit(for: engine)
                                            },
                                            replay: WorkoutReplay(plan: engine.plan, log: engine.log, source: option.workoutSource,
                                                                  units: units)) : nil)
        }
    }

    /// The Crown's binding: any turn means the person is setting the count themselves.
    private var crownReps: Binding<Double> {
        Binding(get: { reps }, set: { value in
            if value != reps { repsAdjusted = true }
            reps = value
        })
    }

    /// Identifies the rep set being worked on right now (nil while resting, paused or timing).
    private var countingKey: String? {
        guard !engine.isPaused, case .working(let position, _) = engine.phase else { return nil }
        let block = engine.plan.blocks[position.block]
        guard needsReps(block.sets[position.set].target) else { return nil }
        return "\(position.block).\(position.set).\(block.exerciseID)"
    }

    private func updateCounting(_ key: String?) {
        guard let key, let exerciseID = key.split(separator: ".", maxSplits: 2).last.map(String.init) else {
            repTracker.stop()
            return
        }
        repsAdjusted = false
        if repTracker.start(exerciseID: exerciseID) {
            reps = 0   // counts up live
        }
    }

    private func prepareReps() {
        guard let set = engine.currentSet else { return }
        if case .reps(let count) = set.target { reps = Double(count) } else { reps = 0 }
    }

    private func activeSeconds(now: Date) -> Double {
        guard let start = engine.startedAt else { return 0 }
        return max(0, (engine.pausedAt ?? now).timeIntervalSince(start) - engine.pausedSeconds)
    }

    private func supersetNote(_ position: WorkoutPosition) -> String {
        if let next = engine.upNext, engine.plan.isSupersetContinuation(from: position, to: next) {
            return "Superset · then \(name(engine.plan.blocks[next.block].exerciseID))"
        }
        return "Superset · rest next"
    }

    // MARK: Formatting

    private func name(_ id: String) -> String { library.exercise(id: id)?.name ?? id }

    private func distanceText(_ meters: Double) -> String {
        let perUnit = units == .imperial ? UnitSystem.metersPerMile : 1000
        return String(format: "%.2f %@", meters / perUnit, units.distanceUnit)
    }

    /// Average pace, like "11:30 /mi".
    private func paceText(seconds: Double) -> String? {
        guard health.distance > 50, seconds > 0 else { return nil }
        let perUnit = units == .imperial ? UnitSystem.metersPerMile : 1000
        let secondsPerUnit = seconds / (health.distance / perUnit)
        guard secondsPerUnit.isFinite, secondsPerUnit < 3600 else { return nil }
        return "\(Self.clock(secondsPerUnit)) /\(units.distanceUnit)"
    }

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
