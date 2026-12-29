import Foundation

struct EchoPowerSample: Codable, Hashable, Sendable {
    let date: Date
    let machine: RogueEchoMachine
    let watts: Int
    let segment: Int
    var position: WorkoutPosition?
}

struct EchoWorkoutTrace: Codable, Hashable, Sendable {
    let power: [EchoPowerSample]
    /// Phone-recorded heart rate, when available. History can also read it from Apple Health.
    let heartRate: [HeartRateSample]
    var equipment: [EchoEquipmentSample]?

    var hasPowerGap: Bool {
        zip(power, power.dropFirst()).contains { previous, next in
            next.segment != previous.segment && next.date.timeIntervalSince(previous.date) > EchoPowerRecorder.continuityLimit
        }
    }
}

struct EchoPowerRecorder {
    static let continuityLimit: TimeInterval = 5
    private(set) var samples: [EchoPowerSample]
    private var previousPosition: WorkoutPosition?

    init(samples: [EchoPowerSample] = []) { self.samples = samples }

    mutating func breakContinuity() { previousPosition = nil }

    mutating func record(watts: Int, machine: RogueEchoMachine, position: WorkoutPosition, at date: Date) {
        guard watts >= 0 else { return }
        let previous = samples.last
        let elapsed = previous.map { date.timeIntervalSince($0.date) }
        if let elapsed, elapsed <= 0 { return }
        let continues = previousPosition == position && previous?.machine == machine && (elapsed ?? .infinity) <= Self.continuityLimit
        // Match the heart-rate recorder's spacing, while always retaining the first point of an interval.
        if continues, let elapsed, elapsed < 2 { return }
        let segment = (previous?.segment ?? -1) + (continues ? 0 : 1)
        samples.append(EchoPowerSample(date: date, machine: machine, watts: watts, segment: segment, position: position))
        previousPosition = position
    }
}
