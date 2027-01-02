import SwiftUI
import WatchKit

/// Runs a workout on the wrist with the same engine as the phone.
/// A workout with weights waits for Start. Reps and weight can be changed there, during a set and during a rest;
/// haptics count down the last seconds and mark the end of each rest.
struct WatchWorkoutView: View {
    let option: WatchWorkoutOption
    let units: UnitSystem
    let maxHeartRate: Double?
    /// The finished workout, or nil if nothing was done.
    let onClose: (CompletedWorkout?) -> Void

    @State private var engine: WorkoutEngine
    @State private var leadIn: WorkoutLeadIn?
    @State private var leadInSeconds = WorkoutLeadIn.seconds
    @State private var repTempo: RepTempo?
    @State private var cardioDistanceRecorder = CardioDistanceRecorder()
    @State private var editing: WatchInputsEdit?
    @State private var confirmEnd = false
    @State private var lastCountdown: Int?
    @StateObject private var health = WatchHealthSession()
    @State private var zoneCoach = ZoneCoach()
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.scenePhase) private var scenePhase
    private let library = ExerciseLibrary.bundled

    init(option: WatchWorkoutOption, units: UnitSystem, maxHeartRate: Double?, onClose: @escaping (CompletedWorkout?) -> Void) {
        self.option = option
        self.units = units
        self.maxHeartRate = maxHeartRate
        self.onClose = onClose
        var engine = WorkoutEngine(plan: option.plan)
        engine.startingWeights = option.plan.blocks.reduce(into: option.startingWeights ?? [:]) { weights, block in
            guard weights[block.exerciseID] == nil,
                  ExerciseLibrary.bundled.exercise(id: block.exerciseID)?.isWeighted == true else { return }
            weights[block.exerciseID] = units.fallbackWeight
        }
        _engine = State(initialValue: engine)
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
                    if leadIn != nil {
                        gettingReady
                    } else if isLuminanceReduced, engine.startedAt != nil, !engine.isFinished {
                        dimmed(now: context.date)
                    } else {
                        content(now: context.date)
                    }
                }
                .onChange(of: context.date) { _, now in tick(now) }
            }
            .onChange(of: engine.currentPosition) { _, position in
                // The set being changed is over.
                if engine.startedAt != nil, editing?.position != position { editing = nil }
            }
            .onChange(of: engine.activeRepTempoPosition) { _, position in
                if repTempo?.position != position { repTempo = nil }
            }
            .onChange(of: engine.isPaused) { _, paused in
                repTempo?.setPaused(workout: paused, at: engine.pausedAt ?? Date())
                cardioDistanceRecorder.breakContinuity()
            }
            .onChange(of: health.distance) { _, meters in
                guard !engine.isPaused, case .working(let position, _) = engine.phase,
                      let exerciseID = engine.currentBlock?.exerciseID,
                      library.exercise(id: exerciseID)?.kind == .cardio else {
                    cardioDistanceRecorder.breakContinuity()
                    return
                }
                cardioDistanceRecorder.record(meters: meters, at: Date(), position: position,
                                              heartRate: health.heartRateSample, maximumGap: 15)
            }
            .navigationTitle(option.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if engine.startedAt == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { onClose(nil) }
                    }
                } else if !engine.isFinished {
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
            // Weights have to be loaded first, so those workouts wait for Start.
            if engine.startedAt == nil, leadIn == nil, !engine.plan.usesWeights() { beginLeadIn() }
        }
        .task(id: engine.startedAt) {
            guard let start = engine.startedAt else { return }
            health.reset()
            await health.start(kind: option.kind, at: start)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, leadIn != nil { beginLeadIn() }
        }
        .sheet(item: $editing) { edit in
            WatchInputsEditor(edit: edit, units: units, fewestReps: isWorking(edit.position) ? 0 : 1,
                              inputs: inputsBinding(edit)) { now in
                if case .resting = engine.phase { return engine.remainingSeconds(at: now) }
                return nil
            }
        }
        .confirmationDialog("End workout?", isPresented: $confirmEnd) {
            Button("End and save") { endEarly() }
            Button("Discard", role: .destructive) { discard() }
            Button("Keep going", role: .cancel) {}
        }
    }

    private var gettingReady: some View {
        VStack(spacing: 6) {
            Text("Get ready").font(.headline)
            Text(leadInSeconds, format: .number)
                .font(.system(.largeTitle, design: .rounded).monospacedDigit())
                .accessibilityLabel("\(leadInSeconds) seconds until the workout starts")
            if let block = engine.currentBlock {
                Text(name(block.exerciseID))
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func beginLeadIn() {
        leadIn = WorkoutLeadIn()
        leadInSeconds = WorkoutLeadIn.seconds
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if engine.isPaused {
            paused
        } else {
            switch engine.phase {
            case .notStarted:
                if engine.plan.usesWeights() {
                    WatchReadyView(exercises: SetupExercise.list(engine), units: units, inputs: { _, listed in listed },
                                   edit: { editing = $0 }, start: beginLeadIn)
                } else {
                    ProgressView()
                }
            case .working(let position, _):
                working(position, now: now)
            case .resting(let next, _, _):
                resting(next, now: now)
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
            if let moment = WorkoutMoment(engine) {
                WatchDimmedMoment(moment: moment, name: name(moment.exerciseID), units: units, now: now)
            }
            if !engine.isPaused, case .working(let position, _) = engine.phase, let repTempo, repTempo.position == position {
                RepTempoDisplay(tempo: repTempo, playCue: WatchRepTempoCue.play)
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
                if library.exercise(id: block.exerciseID)?.kind == .cardio, let targetRPE = planned.targetRPE {
                    Text("Target RPE \(targetRPE)/10").font(.footnote).foregroundStyle(.secondary)
                }
                if let watts = engine.targetWatts(at: now) {
                    Text("Target \("\(Int(watts.rounded())) W")").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
                if library.exercise(id: block.exerciseID)?.kind == .cardio {
                    heartRateTarget(for: position.block)
                    if case .working(_, let since) = engine.phase,
                       let score = cardioDistanceRecorder.liveScore(position: position, startedAt: since, now: now,
                                                                    heartRate: health.heartRateSample, units: units, maximumAge: 15),
                       let value = score.displayValue(at: now) {
                        LabeledContent(score.title, value: value).font(.footnote).monospacedDigit()
                    }
                }
                let inputs = shownInputs(at: position)
                if !inputs.text(in: units).isEmpty {
                    WatchInputsButton(inputs: inputs, units: units) {
                        editing = WatchInputsEdit(position: position, name: name(block.exerciseID))
                    }
                }
                stats
                Button(primaryLabel(target)) { complete(target) }
                    .buttonStyle(.borderedProminent)
                if needsReps(target) {
                    RepTempoControls(position: position, targetReps: engine.target(at: position).prescribedReps,
                                     tempo: $repTempo, playCue: WatchRepTempoCue.play)
                }
                WatchExerciseCue(exerciseID: block.exerciseID)
                Button("Skip set") { engine.skipSet(at: Date()) }
                    .font(.footnote)
                if engine.isInUnlimitedRounds {
                    Button("End rounds") { engine.finishRounds(at: Date()) }
                }
            }
        }
    }

    @ViewBuilder
    private func resting(_ next: WorkoutPosition, now: Date) -> some View {
        if let moment = WorkoutMoment(engine) {
            let exercise = name(moment.exerciseID)
            WatchRestView(moment: moment, name: exercise, units: units, now: now, inputs: moment.inputs) {
                editing = WatchInputsEdit(position: next, name: exercise)
            } addRest: {
                engine.adjustRest(by: 15, at: Date())
            } skip: {
                engine.skipRest(at: Date())
                WKInterfaceDevice.current().play(.start)
            } extra: {
                let set = engine.plan.blocks[next.block].sets[next.set]
                if library.exercise(id: moment.exerciseID)?.kind == .cardio, let effort = set.targetRPE {
                    Text("Target RPE \(effort)/10").font(.footnote)
                }
                if let zone = engine.plan.heartRateZone(at: next.block) {
                    Text("Zone \(zone)").font(.footnote)
                }
                if let watts = engine.plan.blocks[next.block].activeWattTarget { Text("Target \(watts.text)").font(.footnote) }
                stats
                if engine.isInUnlimitedRounds {
                    Button("End rounds") { engine.finishRounds(at: Date()) }
                }
            }
        }
    }

    private func heartRateTarget(for block: Int) -> some View {
        let zone = engine.plan.heartRateZone(at: block)
        return VStack(spacing: 4) {
            Picker("Target heart-rate zone", selection: Binding(
                get: { engine.plan.heartRateZone(at: block) },
                set: { engine.selectHeartRateZone($0, forBlock: block) }
            )) {
                Text("No target").tag(nil as Int?)
                ForEach(HeartRateRange.zones, id: \.self) { number in
                    Text("Zone \(number)").tag(Optional(number))
                }
            }
            .pickerStyle(.navigationLink)
            if let zone, let range = HeartRateRange(zone: zone, maxHeartRate: maxHeartRate) {
                Text("\(range.low)–\(range.high) bpm").monospacedDigit()
                if let bpm = health.heartRate {
                    switch range.status(bpm, margin: ZoneCoach.margin) {
                    case .below: Text("Pick it up")
                    case .inZone: Text("In zone")
                    case .above: Text("Ease off")
                    }
                }
            }
        }
        .font(.footnote)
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
                if !WorkoutTargetChange.changes(in: engine).isEmpty {
                    Text("Review target changes in iPhone workout history.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button("Done") { close() }.buttonStyle(.borderedProminent)
            }
        }
    }

    /// Live heart rate and zone, plus distance and pace on run/walk sessions.
    private var stats: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                heartRateStats
                distanceStats
            }
            VStack(spacing: 4) {
                heartRateStats
                distanceStats
            }
        }
        .font(.footnote.monospacedDigit())
    }

    @ViewBuilder
    private var heartRateStats: some View {
        if let bpm = health.heartRate {
            HStack(spacing: 6) {
                Label("\(Int(bpm))", systemImage: "heart.fill").foregroundStyle(.red)
                if let maxHeartRate, maxHeartRate.isFinite, maxHeartRate > 0 {
                    let zone = HeartRateZones.zone(averageHeartRate: bpm, maxHeartRate: maxHeartRate)
                    Text("Zone \(zone)")
                        .foregroundStyle(Self.zoneColors[zone - 1])
                }
            }
        }
    }

    @ViewBuilder
    private var distanceStats: some View {
        if isDistanceWorkout, health.distance > 0 {
            HStack(spacing: 10) {
                Text(distanceText(health.distance)).foregroundStyle(.green)
                if let pace = paceText(seconds: activeSeconds(now: Date())) {
                    Text(pace).foregroundStyle(.secondary)
                }
            }
        }
    }

    private static let zoneColors: [Color] = [.gray, .blue, .green, .orange, .red]

    // MARK: Actions

    private func tick(_ now: Date) {
        if let leadIn {
            guard scenePhase == .active else { return }
            let remaining = leadIn.remaining()
            if remaining == 0 {
                self.leadIn = nil
                engine.start(at: Date())
                WKInterfaceDevice.current().play(.start)
            } else if remaining != leadInSeconds {
                leadInSeconds = remaining
                if remaining <= 3 { WKInterfaceDevice.current().play(.click) }
            }
            return
        }
        let wasResting = { if case .resting = engine.phase { return true } else { return false } }()
        let wasFinished = engine.isFinished
        engine.tick(now: now)
        countdownHaptic(now: now)
        if let zone = engine.activeHeartRateZone, let range = HeartRateRange(zone: zone, maxHeartRate: maxHeartRate) {
            if let nudge = zoneCoach.update(bpm: health.heartRate, range: range, now: now, active: true),
               let tap = WatchTapRelay.kind(for: .zone(nudge)) {
                WKInterfaceDevice.current().play(tap.haptic)
            }
        } else {
            zoneCoach = ZoneCoach()
        }
        if wasResting, case .working = engine.phase {
            WKInterfaceDevice.current().play(.start)   // rest is over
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
        guard let position = engine.currentPosition else { return }
        let inputs = shownInputs(at: position)
        let result = SetResult(reps: inputs.reps, weight: inputs.weight)
        engine.completeSet(result, at: Date())
        if engine.isFinished { WKInterfaceDevice.current().play(.success) }
    }

    private func endEarly() {
        engine.end(at: Date())
        close()
    }

    private func discard() {
        Task {
            await health.end(at: Date(), save: false)
            onClose(nil)
        }
    }

    private func close() {
        guard let summary = engine.summary else { onClose(nil); return }
        let done = summary.completedSets > 0
        let changes = WorkoutTargetChange.changes(in: engine)
        let distance = cardioDistanceRecorder.intervals
        Task {
            await health.end(at: summary.endedAt, save: done)
            onClose(done ? CompletedWorkout(programSessionID: option.programSessionID, kind: option.kind,
                                            title: engine.plan.title, summary: summary, log: engine.log,
                                            heartRate: HeartRateStats(samples: distance.compactMap(\.heartRate)),
                                            programCredit: option.programSessionID.map { _ in
                                                (option.programTargets ?? ProgramWorkoutTargets(plan: option.plan)).credit(for: engine)
                                            },
                                            replay: WorkoutReplay(plan: engine.plan, log: engine.log, source: option.workoutSource,
                                                                  units: units),
                                            targetChanges: changes.isEmpty ? nil : changes,
                                            targetSourceWorkoutID: changes.isEmpty ? nil : option.workoutSource?.customID ?? option.plan.id,
                                            pauses: engine.completedPauses.isEmpty ? nil : engine.completedPauses,
                                            maxHeartRate: maxHeartRate,
                                            cardioDistance: distance.isEmpty ? nil : distance) : nil)
        }
    }

    private func isWorking(_ position: WorkoutPosition) -> Bool {
        if case .working(position, _) = engine.phase { return true }
        return false
    }

    /// A set for as many reps as possible starts counting at zero.
    private func shownInputs(at position: WorkoutPosition) -> SetInputs {
        var inputs = engine.inputs(at: position)
        if inputs.reps == nil, isWorking(position), needsReps(engine.target(at: position)) { inputs.reps = 0 }
        return inputs
    }

    private func inputsBinding(_ edit: WatchInputsEdit) -> Binding<SetInputs> {
        Binding(get: { shownInputs(at: edit.position) }, set: { new in
            let old = engine.inputs(at: edit.position)
            engine.changeInputs(at: edit.position, reps: new.reps == old.reps ? nil : new.reps,
                                weight: new.weight == old.weight ? nil : new.weight, scope: edit.scope)
        })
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
