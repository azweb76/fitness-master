import Foundation

/// Where the engine is in the plan.
struct WorkoutPosition: Codable, Hashable, Sendable {
    var block: Int
    var set: Int
}

/// What the person actually did in one set.
struct SetResult: Codable, Hashable, Sendable {
    var reps: Int?
    var durationSeconds: Int?
    var weight: Double?
    /// Rate of perceived exertion, 1–10.
    var rpe: Int?
    /// Seconds from the start of the set to each rep the watch counted (for tempo and fatigue).
    var repTimes: [Double]?
    /// Peak upward speed of each rep (m/s) measured by the watch, for velocity loss.
    var repSpeeds: [Double]?

    init(reps: Int? = nil, durationSeconds: Int? = nil, weight: Double? = nil, rpe: Int? = nil) {
        self.reps = reps
        self.durationSeconds = durationSeconds
        self.weight = weight
        self.rpe = rpe
    }
}

struct LoggedSet: Codable, Hashable, Sendable {
    var position: WorkoutPosition
    var exerciseID: String
    var target: SetTarget
    var result: SetResult?
    var skipped: Bool
    var startedAt: Date
    var endedAt: Date
    var repsCorrection: WorkoutSetCorrection?
    var weightCorrection: WorkoutSetCorrection?
}

struct WorkoutSummary: Codable, Hashable, Sendable {
    var startedAt: Date
    var endedAt: Date
    /// Wall time minus paused time.
    var activeSeconds: Int
    var completedSets: Int
    var skippedSets: Int
    /// Sum of reps × weight over weighted sets.
    var volume: Double
    var endedEarly: Bool
}

/// Pure, clock-injected workout state machine:
/// not started → working → (resting →) working … → finished, with pause/resume and skips.
/// Holds no timers; the UI calls `tick(now:)` (e.g. from a `TimelineView`) to advance timed sets and rests.
struct WorkoutEngine: Codable, Hashable, Sendable {
    enum Phase: Codable, Hashable, Sendable {
        case notStarted
        case working(WorkoutPosition, since: Date)
        case resting(next: WorkoutPosition, until: Date, kind: Recovery.Kind)
        case finished(WorkoutSummary)
    }

    private(set) var plan: WorkoutPlan
    private(set) var phase: Phase = .notStarted
    private(set) var log: [LoggedSet] = []
    private(set) var pausedAt: Date?
    private(set) var pausedSeconds: TimeInterval = 0
    private(set) var completedPauses: [DateInterval] = []
    private(set) var startedAt: Date?
    /// Set on snapshots written to recovery and history.
    var indoorBikeSummary: FitnessMachineSummary?
    var rogueMachineSummaries: [RogueEchoMachine: FitnessMachineSummary]?
    var echoPowerSamples: [EchoPowerSample]?
    var echoEquipmentSamples: [EchoEquipmentSample]?
    var cardioDistance: [CardioDistanceInterval]?
    private(set) var waitingForEquipment: Bool?

    init(plan: WorkoutPlan) {
        self.plan = plan
    }

    // MARK: Queries

    var isPaused: Bool { pausedAt != nil }

    var isFinished: Bool {
        if case .finished = phase { return true }
        return false
    }

    var summary: WorkoutSummary? {
        if case .finished(let summary) = phase { return summary }
        return nil
    }

    /// The set being worked, or the one coming up after the current rest.
    var currentPosition: WorkoutPosition? {
        switch phase {
        case .working(let position, _): return position
        case .resting(let next, _, _): return next
        case .notStarted: return plan.setOrder.first
        case .finished: return nil
        }
    }

    var currentBlock: PlannedBlock? { currentPosition.map { plan.blocks[$0.block] } }

    var currentSet: PlannedSet? { currentPosition.map { plan.blocks[$0.block].sets[$0.set] } }

    var activeRepTempoPosition: WorkoutPosition? {
        guard case .working(let position, _) = phase, let target = currentSet?.target else { return nil }
        switch target {
        case .reps, .maxReps, .repsInTime: return position
        case .duration, .maxDuration: return nil
        }
    }

    var activeHeartRateZone: Int? {
        guard !isPaused, case .working(let position, _) = phase else { return nil }
        return plan.heartRateZone(at: position.block)
    }

    mutating func selectHeartRateZone(_ zone: Int?, forBlock index: Int, library: ExerciseLibrary = .bundled) {
        guard !isPaused, case .working(let position, _) = phase, position.block == index,
              library.exercise(id: plan.blocks[index].exerciseID)?.kind == .cardio,
              zone.map(HeartRateRange.zones.contains) ?? true else { return }
        plan.blocks[index].heartRateTarget = zone.map(PlannedBlock.HeartRateTarget.zone) ?? .off
    }

    /// The set after the current one, for "Next up".
    var upNext: WorkoutPosition? {
        guard let currentPosition, let next = nextPosition(after: currentPosition) else { return nil }
        if isInUnlimitedRounds, currentBlockRange?.contains(next.block) != true { return nil }
        return next
    }

    /// Seconds left on a timed set or rest; nil when untimed. Frozen while paused.
    func remainingSeconds(at now: Date) -> TimeInterval? {
        let clock = pausedAt ?? now
        switch phase {
        case .working(let position, let since):
            guard let limit = set(at: position).target.timeLimitSeconds else { return nil }
            return max(0, TimeInterval(limit) - clock.timeIntervalSince(since))
        case .resting(_, let until, _):
            return max(0, until.timeIntervalSince(clock))
        case .notStarted, .finished:
            return nil
        }
    }

    /// Seconds spent on the current set so far (for open-ended holds). Frozen while paused.
    func elapsedSeconds(at now: Date) -> TimeInterval? {
        guard case .working(_, let since) = phase else { return nil }
        return max(0, (pausedAt ?? now).timeIntervalSince(since))
    }

    /// Sets logged as done or skipped so far.
    var finishedSetCount: Int { log.count }

    /// Workout time so far, not counting pauses (for water reminders and time caps).
    func activeSeconds(at now: Date) -> TimeInterval {
        if case .finished(let summary) = phase { return TimeInterval(summary.activeSeconds) }
        guard let startedAt else { return 0 }
        let clock = pausedAt ?? now
        return max(0, clock.timeIntervalSince(startedAt) - pausedSeconds)
    }

    // MARK: Commands

    mutating func start(at now: Date) {
        guard case .notStarted = phase else { return }
        startedAt = now
        if let first = plan.setOrder.first {
            phase = .working(first, since: now)
        } else {
            finish(at: now, early: false)
        }
    }

    /// Log the current set as done and move to its recovery (or the next set).
    mutating func completeSet(_ result: SetResult, at now: Date) {
        guard !isPaused, case .working(let position, let since) = phase else { return }
        var result = result
        switch set(at: position).target {
        case .duration, .maxDuration:
            // Timed sets ended by hand log the time actually held.
            if result.durationSeconds == nil {
                result.durationSeconds = Int(max(0, now.timeIntervalSince(since)).rounded())
            }
        case .reps, .maxReps, .repsInTime:
            break
        }
        record(position, result: result, skipped: false, from: since, to: now)
        advance(after: position, at: now, recovery: recovery(after: position, since: since, end: now))
    }

    /// Skip the current set. Recovery after a skipped set is skipped too.
    mutating func skipSet(at now: Date) {
        guard !isPaused, case .working(let position, let since) = phase else { return }
        record(position, result: nil, skipped: true, from: since, to: now)
        advance(after: position, at: now, recovery: .none)
    }

    /// Skip every remaining set of the current exercise (or, while resting, the upcoming one).
    mutating func skipExercise(at now: Date) {
        guard !isPaused else { return }
        let first: WorkoutPosition
        var firstStartedAt = now
        switch phase {
        case .working(let current, let since):
            first = current
            firstStartedAt = since
        case .resting(let next, _, _):
            first = next
        case .notStarted, .finished:
            return
        }
        let setCount = plan.blocks[first.block].sets.count
        for index in first.set..<setCount {
            let position = WorkoutPosition(block: first.block, set: index)
            record(position, result: nil, skipped: true, from: index == first.set ? firstStartedAt : now, to: now)
        }
        // In a superset the partner exercises carry on; their sets aren't logged yet.
        advance(after: first, at: now, recovery: .none)
    }

    /// The block (or superset) the person is on: the current exercise, or the next one while resting.
    var currentBlockRange: Range<Int>? {
        let position: WorkoutPosition
        switch phase {
        case .working(let current, _): position = current
        case .resting(let next, _, _): position = next
        case .notStarted, .finished: return nil
        }
        return plan.blockRange(containing: position.block)
    }

    /// True when the current exercise is part of a superset.
    var isInSuperset: Bool { (currentBlockRange?.count ?? 0) > 1 }

    var isInUnlimitedRounds: Bool { currentBlock?.unlimitedRounds == true && currentBlockRange != nil }

    mutating func finishRounds(at now: Date) {
        guard isInUnlimitedRounds, let range = currentBlockRange else { return }
        if isPaused { resume(at: now) }
        if let next = plan.setOrder.first(where: { $0.block >= range.upperBound }) {
            phase = .working(next, since: now)
        } else {
            finish(at: now, early: false)
        }
    }

    /// Adds one more set to the current exercise, or one more round to the current superset
    /// (a set of each exercise in it), copying the last set's target and weight.
    mutating func addRound() {
        guard let range = currentBlockRange else { return }
        appendRound(to: range)
    }

    private mutating func appendRound(to range: Range<Int>) {
        for index in range {
            let count = plan.blocks[index].sets.count
            guard var last = plan.blocks[index].sets.last else { continue }
            // The final set may have had its rest removed (end of workout); give it the round's rest back.
            if last.recovery == .none, count >= 2 {
                plan.blocks[index].sets[count - 1].recovery = plan.blocks[index].sets[count - 2].recovery
            }
            last.customSetIndex = nil
            plan.blocks[index].sets.append(last)
        }
    }

    /// End the rest now.
    mutating func skipRest(at now: Date) {
        guard !isPaused, case .resting(let next, _, _) = phase else { return }
        phase = .working(next, since: now)
    }

    /// Change the current rest by `seconds` (e.g. +15 / −15 buttons). Never below now.
    mutating func adjustRest(by seconds: TimeInterval, at now: Date) {
        guard case .resting(let next, let until, let kind) = phase else { return }
        let clock = pausedAt ?? now
        phase = .resting(next: next, until: max(clock, until.addingTimeInterval(seconds)), kind: kind)
    }

    var canExtendCurrentTimedSet: Bool {
        guard !isPaused, plan.interval == nil, case .working = phase,
              let set = currentSet, case .duration = set.target, set.windowSeconds == nil else { return false }
        return true
    }

    mutating func extendCurrentTimedSet(by seconds: Int, at now: Date) {
        guard seconds > 0, canExtendCurrentTimedSet,
              case .working(let position, let since) = phase,
              case .duration(let duration) = set(at: position).target,
              now.timeIntervalSince(since) < Double(duration) else { return }
        let (extended, overflow) = duration.addingReportingOverflow(seconds)
        guard !overflow else { return }
        plan.blocks[position.block].sets[position.set].target = .duration(seconds: extended)
    }

    mutating func pause(at now: Date) {
        guard pausedAt == nil else { return }
        switch phase {
        case .working, .resting: pausedAt = now
        case .notStarted, .finished: return
        }
    }

    /// Resume, shifting the running clock by the paused time so nothing elapses while paused.
    mutating func resume(at now: Date) {
        guard let pausedAt else { return }
        let delta = max(0, now.timeIntervalSince(pausedAt))
        pausedSeconds += delta
        if delta > 0 { completedPauses.append(DateInterval(start: pausedAt, end: now)) }
        self.pausedAt = nil
        waitingForEquipment = nil
        switch phase {
        case .working(let position, let since):
            phase = .working(position, since: since.addingTimeInterval(delta))
        case .resting(let next, let until, let kind):
            phase = .resting(next: next, until: until.addingTimeInterval(delta), kind: kind)
        case .notStarted, .finished:
            break
        }
    }

    /// Advance time: ends a timed set when its clock runs out (logging the full time) and ends rests.
    /// An AMRAP ends when its time cap is reached.
    mutating func tick(now: Date, equipmentReady: (WorkoutPosition) -> Bool = { _ in true }) {
        while true {
            if case .working(let position, let since) = phase {
                if !equipmentReady(position) {
                    if !isPaused {
                        pause(at: since)
                        waitingForEquipment = true
                    }
                    return
                }
                if waitingForEquipment == true { resume(at: now) }
            }
            guard !isPaused else { return }
            if let cap = plan.interval?.capSeconds, let startedAt, !isFinished, activeSeconds(at: now) >= TimeInterval(cap) {
                let end = startedAt.addingTimeInterval(TimeInterval(cap) + pausedSeconds)
                finish(at: min(now, max(end, startedAt)), early: false)
                return
            }
            switch phase {
            case .working(let position, let since):
                let target = set(at: position).target
                guard let limit = target.timeLimitSeconds else { return }
                let end = since.addingTimeInterval(TimeInterval(limit))
                guard now >= end else { return }
                if case .repsInTime = target {
                    // Reps still need to be entered; hold here until completeSet.
                    return
                }
                record(position, result: SetResult(durationSeconds: limit), skipped: false, from: since, to: end)
                advance(after: position, at: end, recovery: recovery(after: position, since: since, end: end))
            case .resting(let next, let until, _):
                guard now >= until else { return }
                phase = .working(next, since: until)
            case .notStarted, .finished:
                return
            }
        }
    }

    /// End the workout now. Unvisited sets are not logged.
    mutating func end(at now: Date) {
        switch phase {
        case .notStarted, .finished: return
        case .working, .resting:
            if pausedAt != nil { resume(at: now) }
            finish(at: now, early: true)
        }
    }

    /// AMRAP: seconds left before the time cap. Frozen while paused.
    func capRemainingSeconds(at now: Date) -> TimeInterval? {
        guard let cap = plan.interval?.capSeconds else { return nil }
        return max(0, TimeInterval(cap) - activeSeconds(at: now))
    }

    /// EMOM: seconds left in the current minute (the set's window). Frozen while paused.
    func windowRemainingSeconds(at now: Date) -> TimeInterval? {
        guard case .working(let position, let since) = phase, let window = set(at: position).windowSeconds else { return nil }
        return max(0, TimeInterval(window) - (pausedAt ?? now).timeIntervalSince(since))
    }

    // MARK: Internals

    private func set(at position: WorkoutPosition) -> PlannedSet {
        plan.blocks[position.block].sets[position.set]
    }

    /// The set's recovery, or for an EMOM set the rest of its window.
    private func recovery(after position: WorkoutPosition, since: Date, end: Date) -> Recovery {
        let planned = set(at: position)
        guard let window = planned.windowSeconds else { return planned.recovery }
        let left = TimeInterval(window) - end.timeIntervalSince(since)
        return .rest(max(0, Int(left.rounded())))
    }

    /// The next set in plan order (supersets alternate) that hasn't been logged yet.
    private func nextPosition(after position: WorkoutPosition) -> WorkoutPosition? {
        let order = plan.setOrder
        guard let index = order.firstIndex(of: position) else { return nil }
        let done = Set(log.map(\.position))
        return order[(index + 1)...].first { !done.contains($0) && $0 != position }
    }

    private mutating func advance(after position: WorkoutPosition, at now: Date, recovery: Recovery) {
        var next = nextPosition(after: position)
        if plan.blocks[position.block].unlimitedRounds == true {
            let group = plan.blockRange(containing: position.block)
            if next.map({ !group.contains($0.block) }) ?? true {
                appendRound(to: group)
                next = nextPosition(after: position)
            }
        }
        guard let next else {
            finish(at: now, early: false)
            return
        }
        // Inside a superset round the next exercise follows straight away.
        let recovery = plan.isSupersetContinuation(from: position, to: next) ? .none : recovery
        if recovery.seconds > 0 {
            phase = .resting(next: next, until: now.addingTimeInterval(TimeInterval(recovery.seconds)), kind: recovery.kind)
        } else {
            phase = .working(next, since: now)
        }
    }

    private mutating func record(_ position: WorkoutPosition, result: SetResult?, skipped: Bool, from: Date, to: Date) {
        let planned = set(at: position)
        log.append(LoggedSet(
            position: position,
            exerciseID: plan.blocks[position.block].exerciseID,
            target: planned.target,
            result: result,
            skipped: skipped,
            startedAt: from,
            endedAt: to
        ))
    }

    private mutating func finish(at now: Date, early: Bool) {
        let start = startedAt ?? now
        let completed = log.filter { !$0.skipped }
        let volume = completed.reduce(0.0) { total, entry in
            guard let reps = entry.result?.reps, let weight = entry.result?.weight else { return total }
            return total + Double(reps) * weight
        }
        let active = max(0, now.timeIntervalSince(start) - pausedSeconds)
        phase = .finished(WorkoutSummary(
            startedAt: start,
            endedAt: now,
            activeSeconds: Int(active.rounded()),
            completedSets: completed.count,
            skippedSets: log.count - completed.count,
            volume: volume,
            endedEarly: early
        ))
    }
}
