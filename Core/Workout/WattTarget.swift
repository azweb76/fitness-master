import Foundation

/// Power to hold on a machine that reports watts: steady, or ramping up or down from a start to an end.
struct WattTarget: Codable, Hashable, Sendable {
    static let range = 25...1000
    static let step = 5.0
    /// How far off still counts as holding it.
    static let tolerance = 0.1

    enum Status: Hashable, Sendable { case below, onTarget, above }

    private(set) var start: Int
    /// Nil until it's set, and then the end is the same as the start, wherever that goes.
    private(set) var end: Int?

    init(_ start: Int, to end: Int? = nil) {
        self.start = start.clamped(to: Self.range)
        self.end = end?.clamped(to: Self.range)
    }

    mutating func setStart(_ watts: Int) { start = watts.clamped(to: Self.range) }
    mutating func setEnd(_ watts: Int) { end = watts.clamped(to: Self.range) }

    var isRamp: Bool { end.map { $0 != start } ?? false }
    /// Halfway through a ramp, or the whole of a steady target.
    var average: Double { watts(at: 0.5) }

    /// The watts a part of the way through, from 0 to 1.
    func watts(at progress: Double) -> Double {
        Double(start) + Double((end ?? start) - start) * progress.clamped(to: 0...1)
    }

    /// Moves the whole target, ramp and all. It stops where either end would leave the range.
    mutating func shift(up: Bool) {
        let low = min(start, end ?? start), high = max(start, end ?? start), step = Int(Self.step)
        let change = up ? min(step, Self.range.upperBound - high) : -min(step, low - Self.range.lowerBound)
        start += change
        if let end { self.end = end + change }
    }

    static func status(watts: Double, target: Double) -> Status {
        if watts < target * (1 - tolerance) { return .below }
        return watts > target * (1 + tolerance) ? .above : .onTarget
    }

    /// The Echo machines, and the plain air bike, which connects to an Echo Bike's monitor.
    static func machine(for exerciseID: String) -> RogueEchoMachine? {
        RogueEchoMachine.forExercise(exerciseID)
            ?? (exerciseID == RogueEchoMachine.bike.genericExerciseID ? .bike : nil)
    }

    /// "150 W" or "150 to 200 W".
    var text: String {
        guard isRamp, let end else { return String(localized: "\(start) W") }
        return String(localized: "\(start) to \(end) W")
    }
}

extension PlannedBlock {
    /// The target, unless the exercise was swapped for one without a power reading.
    var activeWattTarget: WattTarget? { WattTarget.machine(for: exerciseID) == nil ? nil : wattTarget }
}

extension WorkoutEngine {
    /// The watts to hold right now. Nil without a target, and during a rest.
    func targetWatts(at now: Date) -> Double? {
        guard case .working(let position, _) = phase, let target = plan.blocks[position.block].activeWattTarget else { return nil }
        // A set without a time limit has no end to ramp to.
        guard let limit = currentSet?.target.timeLimitSeconds, limit > 0 else { return Double(target.start) }
        return target.watts(at: (elapsedSeconds(at: now) ?? 0) / Double(limit))
    }

    mutating func setWattTarget(_ target: WattTarget?, forBlock index: Int) {
        guard !isPaused, case .working(let position, _) = phase, position.block == index,
              WattTarget.machine(for: plan.blocks[index].exerciseID) != nil else { return }
        plan.blocks[index].wattTarget = target
    }
}
