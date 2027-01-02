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
    /// Reps and weights the person changed, by set. The plan stays as prescribed, so progress, credit and the
    /// target review at the end still compare with it.
    private(set) var changedInputs: [WorkoutPosition: SetInputs]?
    /// Reps entered for the set being worked: what was done, not a new target.
    private(set) var repsDone: Int?
    /// The weight an exercise starts at when its plan names none.
    var startingWeights: [String: Double]?
    /// A repeated workout keeps each set's own weight instead of following the set before it.
    var keepsPlannedWeights: Bool?
    /// First block of each exercise (or superset) in the order it's being done, once the person has picked one.
    private(set) var chosenOrder: [Int]?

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

    /// Sets, changes or removes the watts to hold in the block being worked on.
    mutating func setWattTarget(_ target: WattTarget?, forBlock index: Int) {
        guard !isPaused, case .working(let position, _) = phase, position.block == index,
              WattTarget.machine(for: plan.blocks[index].exerciseID) != nil else { return }
        plan.blocks[index].wattTarget = target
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

    /// How long the current rest is from start to finish, including time added or taken off, but not pauses.
    var restLength: TimeInterval? {
        guard case .resting(_, let until, _) = phase, let began = log.last?.endedAt else { return nil }
        let paused = completedPauses.filter { $0.start >= began }.reduce(0) { $0 + $1.duration }
        return max(0, until.timeIntervalSince(began) - paused)
    }

    // MARK: Reps and weight

    /// What a set asks for, with the reps as the person changed them.
    func target(at position: WorkoutPosition) -> SetTarget {
        let target = set(at: position).target
        guard case .reps = target, let reps = changedInputs?[position]?.reps else { return target }
        return .reps(reps)
    }

    /// The reps and weight a set that isn't done yet will be logged with.
    /// Weight, in order: changed by hand, set for this very set, used in the set before, planned, suggested.
    func inputs(at position: WorkoutPosition, library: ExerciseLibrary = .bundled) -> SetInputs {
        let planned = set(at: position), exerciseID = plan.blocks[position.block].exerciseID
        var inputs = SetInputs(reps: target(at: position).prescribedReps)
        if let repsDone, isWorking(position) { inputs.reps = repsDone }
        guard library.exercise(id: exerciseID)?.isWeighted == true else { return inputs }
        let ownWeight = keepsPlannedWeights == true || planned.usesSetWeight == true ? planned.weight : nil
        let lastUsed = log.last { $0.exerciseID == exerciseID && !$0.skipped }?.result?.weight
        inputs.weight = changedInputs?[position]?.weight ?? ownWeight ?? lastUsed ?? planned.weight
            ?? startingWeights?[exerciseID]
        return inputs
    }

    enum InputScope: String, Codable, Sendable {
        /// Only this set.
        case thisSet
        /// This set and the exercise's later sets that ask for the same, so equal sets move together
        /// and a set that was planned heavier or lighter keeps its own value.
        case matchingSets
    }

    /// Changes the reps or weight of a set that isn't done yet, before starting, during a rest or mid-set.
    /// Mid-set, reps are what was done, so they never touch the sets after it. Returns false when nothing could change.
    @discardableResult
    mutating func changeInputs(at position: WorkoutPosition, reps: Int? = nil, weight: Double? = nil,
                               scope: InputScope = .matchingSets, library: ExerciseLibrary = .bundled) -> Bool {
        guard !isFinished, plan.blocks.indices.contains(position.block),
              plan.blocks[position.block].sets.indices.contains(position.set) else { return false }
        let done = Set(log.map(\.position)), order = setOrder
        guard !done.contains(position), let index = order.firstIndex(of: position) else { return false }
        let exerciseID = plan.blocks[position.block].exerciseID
        let later = order[(index + 1)...].filter { !done.contains($0) && plan.blocks[$0.block].exerciseID == exerciseID }
        let old = inputs(at: position, library: library)
        var changes = changedInputs ?? [:]
        var changed = false

        if let reps = reps.map({ min(max($0, SetInputs.repRange.lowerBound), SetInputs.repRange.upperBound) }) {
            if isWorking(position) {
                switch set(at: position).target {
                case .reps, .maxReps, .repsInTime:
                    repsDone = reps
                    changed = true
                case .duration, .maxDuration: break
                }
            } else if case .reps(let asked) = target(at: position), reps > 0 {
                let moving = scope == .matchingSets ? later.filter { target(at: $0) == .reps(asked) } : []
                for each in [position] + moving { changes[each, default: SetInputs()].reps = reps }
                changed = true
            }
        }
        if let weight, weight.isFinite, library.exercise(id: exerciseID)?.isWeighted == true {
            let value = min(max(weight, SetInputs.weightRange.lowerBound), SetInputs.weightRange.upperBound)
            for each in later {
                let current = inputs(at: each, library: library).weight
                // Later sets follow the weight used before them, so one that stays put has to say so.
                if scope == .matchingSets, current == old.weight { changes[each, default: SetInputs()].weight = value }
                else if let current { changes[each, default: SetInputs()].weight = current }
            }
            changes[position, default: SetInputs()].weight = value
            changed = true
        }
        if !changes.isEmpty { changedInputs = changes }
        return changed
    }

    /// Keeps what was changed on the ready screen when the plan is rebuilt there (another location or length).
    mutating func keepInputs(from old: WorkoutEngine) {
        guard case .notStarted = phase, let changes = old.changedInputs else { return }
        /// The nth block of an exercise, so a block that was left out doesn't shift the rest.
        func places(_ plan: WorkoutPlan) -> [(id: String, nth: Int)] {
            var seen: [String: Int] = [:]
            return plan.blocks.map { block in
                defer { seen[block.exerciseID, default: 0] += 1 }
                return (block.exerciseID, seen[block.exerciseID, default: 0])
            }
        }
        let before = places(old.plan)
        var kept: [WorkoutPosition: SetInputs] = [:]
        for (block, place) in places(plan).enumerated() {
            guard let source = before.firstIndex(where: { $0 == place }) else { continue }
            for index in plan.blocks[block].sets.indices {
                guard var inputs = changes[WorkoutPosition(block: source, set: index)] else { continue }
                if plan.blocks[block].sets[index].target.prescribedReps == nil { inputs.reps = nil }
                kept[WorkoutPosition(block: block, set: index)] = inputs
            }
        }
        changedInputs = kept.isEmpty ? nil : kept
    }

    private func isWorking(_ position: WorkoutPosition) -> Bool {
        if case .working(position, _) = phase { return true }
        return false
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
        repsDone = nil
        let order = setOrder, done = Set(log.map(\.position))
        let last = order.lastIndex { range.contains($0.block) } ?? order.endIndex - 1
        if let next = order[(last + 1)...].first(where: { !done.contains($0) }) {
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
            // A new round asks for what the last one was changed to.
            if let changed = changedInputs?[WorkoutPosition(block: index, set: count - 1)] {
                changedInputs?[WorkoutPosition(block: index, set: count)] = changed
            }
        }
    }

    /// The plan's sets, in the order the person is doing the exercises.
    private var setOrder: [WorkoutPosition] {
        guard let chosenOrder else { return plan.setOrder }
        let groups = Dictionary(grouping: plan.setOrder) { plan.blockRange(containing: $0.block).lowerBound }
        return chosenOrder.flatMap { groups[$0] ?? [] }
    }

    /// Exercises (or supersets, as one range) that can be done instead of the current one, in order.
    /// Empty for timed intervals and open-ended rounds, where the order is the workout.
    var exerciseChoices: [Range<Int>] {
        guard plan.interval == nil, !isInUnlimitedRounds, let current = currentBlockRange else { return [] }
        let done = Set(log.map(\.position))
        var choices: [Range<Int>] = []
        for position in setOrder where !done.contains(position) {
            let range = plan.blockRange(containing: position.block)
            if range != current, !choices.contains(range) { choices.append(range) }
        }
        return choices
    }

    /// Sets of an exercise that aren't logged yet.
    func setsLeft(inBlock block: Int) -> Int {
        plan.blocks[block].sets.count - Set(log.map(\.position)).count { $0.block == block }
    }

    /// Do another exercise now. What's left of the current one isn't skipped: it comes right after.
    /// A rest keeps running; a set that was under way starts over when its turn comes.
    mutating func chooseExercise(block: Int, at now: Date) {
        guard !isPaused, let current = currentBlockRange,
              let choice = exerciseChoices.first(where: { $0.contains(block) }) else { return }
        var order = chosenOrder ?? plan.setOrder.reduce(into: [Int]()) { starts, position in
            let start = plan.blockRange(containing: position.block).lowerBound
            if !starts.contains(start) { starts.append(start) }
        }
        order.removeAll { $0 == choice.lowerBound }
        guard let index = order.firstIndex(of: current.lowerBound) else { return }
        order.insert(choice.lowerBound, at: index)
        let done = Set(log.map(\.position))
        guard let next = plan.setOrder.first(where: { choice.contains($0.block) && !done.contains($0) }) else { return }
        chosenOrder = order
        repsDone = nil
        if case .resting(_, let until, let kind) = phase {
            phase = .resting(next: next, until: until, kind: kind)
        } else {
            phase = .working(next, since: now)
        }
    }

    /// The block an exercise's next set is in: the current one when it's that exercise, else the next with sets left.
    private func blockLeft(of exerciseID: String) -> Int? {
        guard let currentPosition else { return nil }
        let done = Set(log.map(\.position))
        return ([currentPosition] + setOrder).first {
            !done.contains($0) && plan.blocks[$0.block].exerciseID == exerciseID
        }?.block
    }

    /// Timed intervals keep their exercises, and cardio may be tied to a connected machine.
    func canSwap(_ exercise: Exercise) -> Bool {
        startedAt != nil && plan.interval == nil && exercise.kind != .cardio && blockLeft(of: exercise.id) != nil
    }

    /// Does another exercise for the sets of this one that are left. Logged sets keep the exercise they were done with.
    /// A rest keeps running; a set that was under way starts over.
    @discardableResult
    mutating func swap(_ old: Exercise, for new: Exercise, startingWeight: Double?, at now: Date) -> Bool {
        guard canSwap(old), old.id != new.id, new.kind == old.kind, let block = blockLeft(of: old.id) else { return false }
        let done = Set(log.map(\.position))
        for index in plan.blocks[block].sets.indices {
            let position = WorkoutPosition(block: block, set: index)
            guard !done.contains(position) else { continue }
            plan.blocks[block].sets[index] = SoreSpotSwap.convert(plan.blocks[block].sets[index], from: old, to: new)
            changedInputs?[position]?.weight = nil
            if old.metric != new.metric { changedInputs?[position] = nil }
        }
        plan.blocks[block].exerciseID = new.id
        plan.blocks[block].movementSourceID = nil
        if let startingWeight, new.isWeighted { startingWeights = (startingWeights ?? [:]).merging([new.id: startingWeight]) { $1 } }
        if case .working(let position, _) = phase, position.block == block {
            repsDone = nil
            waitingForEquipment = nil
            phase = .working(position, since: pausedAt ?? now)
        }
        return true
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
                record(position, result: SetResult(durationSeconds: limit, weight: inputs(at: position).weight),
                       skipped: false, from: since, to: end)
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
        guard let window = planned.windowSeconds else {
            // The plan's last set has no rest. When it's done early, more sets follow, so it gets its exercise's rest.
            if chosenOrder != nil, planned.recovery == .none, position.set > 0, position == plan.setOrder.last {
                return plan.blocks[position.block].sets[position.set - 1].recovery
            }
            return planned.recovery
        }
        let left = TimeInterval(window) - end.timeIntervalSince(since)
        return .rest(max(0, Int(left.rounded())))
    }

    /// The next set in plan order (supersets alternate) that hasn't been logged yet.
    private func nextPosition(after position: WorkoutPosition) -> WorkoutPosition? {
        let order = setOrder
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
        repsDone = nil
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
