import Foundation

/// Zone 2: long, steady, easy cardio at 60 to 70% of max heart rate, where you can still talk in full sentences.
/// A Zone 2 workout is a short warm-up, one long steady stretch and a short cool-down, all on one activity.
enum ZoneTwo {
    static let zone = 2
    /// Workout lengths offered, in minutes.
    static let lengths = [30, 45, 60]
    static let warmUpSeconds = 300
    static let coolDownSeconds = 300
    /// The steady stretch's label. The coach nudges only during this part.
    static let label = "Zone 2"
    static let warmUpLabel = "Warm-up"
    static let coolDownLabel = "Cool-down"

    /// A common weekly target for easy aerobic work.
    static let defaultWeeklyGoalMinutes = 150
    static let weeklyGoalOptions = [60, 90, 120, 150, 180, 240, 300]

    /// Steady cardio that suits a long easy effort, in order of preference. Outdoor ones first.
    static let candidates = [
        ExerciseLibrary.ID.briskWalk, "hike", "bike-ride", ExerciseLibrary.ID.easyRun,
        OutdoorCardio.treadmillWalk, OutdoorCardio.treadmillRun, "stationary-bike", "air-bike",
        "elliptical", "rowing-machine", "ski-trainer", OutdoorCardio.indoorWalk,
        RogueEchoMachine.bike.exerciseID, RogueEchoMachine.rower.exerciseID, RogueEchoMachine.ski.exerciseID,
    ]

    /// The activities available with the equipment at the workout location.
    static func activities(equipment: Set<Equipment>, library: ExerciseLibrary = .bundled) -> [String] {
        candidates.filter { library.exercise(id: $0)?.isAvailable(with: equipment) == true }
    }

    static func catalogID(for exerciseID: String) -> WorkoutCatalogID {
        // Keep the saved favorite for the former mixed treadmill option.
        .zoneTwo(exerciseID == OutdoorCardio.treadmillWalk ? OutdoorCardio.treadmill : exerciseID)
    }

    static func make(exerciseID: String, minutes: Int, library: ExerciseLibrary = .bundled,
                     exactDuration: Bool = false) -> WorkoutPlan {
        let length = exactDuration ? max(11, minutes) : lengths.min { abs($0 - minutes) < abs($1 - minutes) } ?? 45
        let steadySeconds = length * 60 - warmUpSeconds - coolDownSeconds
        func part(_ seconds: Int, _ section: WorkoutSection, _ label: String) -> PlannedBlock {
            var block = PlannedBlock(exerciseID, section: section, sets: [PlannedSet(.duration(seconds: seconds))])
            block.label = label
            return block
        }
        let name = library.exercise(id: exerciseID)?.name ?? exerciseID
        var plan = WorkoutPlan(title: "Zone 2 · \(name) · \(length) min", blocks: [
            part(warmUpSeconds, .warmUp, warmUpLabel),
            part(steadySeconds, .main, label),
            part(coolDownSeconds, .coolDown, coolDownLabel),
        ])
        plan.targetZone = zone
        return plan
    }

    /// True while the workout is in its steady Zone 2 stretch (not warming up, cooling down, paused or done).
    static func isSteady(_ engine: WorkoutEngine) -> Bool {
        guard engine.plan.targetZone != nil, !engine.isPaused,
              case .working(let position, _) = engine.phase else { return false }
        return engine.plan.blocks[position.block].section == .main
    }

    /// Minutes in Zone 2 this week (Monday or Sunday start, as the calendar has it), from workouts
    /// that recorded live heart rate in the app.
    static func minutesThisWeek(_ workouts: [CompletedWorkout], now: Date, calendar: Calendar = .current) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return 0 }
        let seconds = workouts
            .filter { week.contains($0.date) }
            .compactMap { $0.heartRateSummary?.zoneSeconds[zone] }
            .reduce(0, +)
        return Int((seconds / 60).rounded())
    }
}

/// The heart rates of one zone for a given max heart rate, in whole beats per minute.
struct HeartRateRange: Codable, Hashable, Sendable {
    static let zones = 1...5
    var low: Int
    var high: Int

    /// Zone edges as a fraction of max heart rate (see HeartRateZones).
    private static let edges: [Double] = [0.5, 0.6, 0.7, 0.8, 0.9, 1.0]

    init(low: Int, high: Int) {
        self.low = low
        self.high = high
    }

    /// Nil when there's no max heart rate to work from.
    init?(zone: Int, maxHeartRate: Double?) {
        guard let max = maxHeartRate, max.isFinite, max > 0, Self.zones.contains(zone) else { return nil }
        low = Int((max * Self.edges[zone - 1] + 1e-9).rounded())
        high = Int((max * Self.edges[zone] + 1e-9).rounded())
    }

    enum Status: Hashable, Sendable { case below, inZone, above }

    /// Where a reading sits. Readings within `margin` beats of an edge count as in the zone, so sensor
    /// wobble at the edge doesn't flip the status back and forth.
    func status(_ bpm: Double, margin: Double = 0) -> Status {
        if bpm < Double(low) - margin { return .below }
        if bpm > Double(high) + margin { return .above }
        return .inZone
    }
}

/// A nudge to get back into the target zone.
enum ZoneNudge: Hashable, Sendable {
    case easeOff, pickUp, backInZone
}

/// Decides when to nudge during the steady stretch: only after the heart rate has been out of the zone
/// for a while, again if it stays out, and once when it comes back. Pure, so it can be tested.
struct ZoneCoach: Sendable {
    /// Seconds out of the zone before the first nudge.
    static let grace: TimeInterval = 20
    /// Seconds between nudges while it stays out.
    static let repeatEvery: TimeInterval = 90
    /// Beats past an edge that still count as in the zone.
    static let margin: Double = 2

    private var outSide: HeartRateRange.Status?
    private var outSince: Date?
    private var lastNudge: Date?
    private var nudged = false
    private var targetRange: HeartRateRange?

    init() {}

    /// Call on every tick. `active` is false outside the steady stretch (warm-up, cool-down, pause):
    /// then nothing is said and the timers start over.
    mutating func update(bpm: Double?, range: HeartRateRange, now: Date, active: Bool) -> ZoneNudge? {
        guard active else {
            self = ZoneCoach()
            return nil
        }
        if targetRange != range {
            self = ZoneCoach()
            targetRange = range
        }
        guard let bpm else { return nil }   // no reading yet, or a gap: keep waiting
        let status = range.status(bpm, margin: Self.margin)
        guard status != .inZone else {
            let wasNudged = nudged
            self = ZoneCoach()
            return wasNudged ? .backInZone : nil
        }
        if status != outSide {
            outSide = status
            outSince = now
            lastNudge = nil
        }
        guard let since = outSince, now.timeIntervalSince(since) >= Self.grace else { return nil }
        if let last = lastNudge, now.timeIntervalSince(last) < Self.repeatEvery { return nil }
        lastNudge = now
        nudged = true
        return status == .above ? .easeOff : .pickUp
    }
}
