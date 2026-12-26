import Foundation

struct EchoPowerSample: Codable, Hashable, Sendable {
    let date: Date
    let machine: RogueEchoMachine
    let watts: Int
    let segment: Int
}

struct EchoWorkoutTrace: Codable, Hashable, Sendable {
    let power: [EchoPowerSample]
    /// Phone-recorded heart rate, when available. History can also read it from Apple Health.
    let heartRate: [HeartRateSample]
}

struct EchoPowerRecorder {
    private(set) var samples: [EchoPowerSample]
    private var previousPosition: WorkoutPosition?

    init(samples: [EchoPowerSample] = []) { self.samples = samples }

    mutating func breakContinuity() { previousPosition = nil }

    mutating func record(watts: Int, machine: RogueEchoMachine, position: WorkoutPosition, at date: Date) {
        guard watts >= 0 else { return }
        let previous = samples.last
        let elapsed = previous.map { date.timeIntervalSince($0.date) }
        if let elapsed, elapsed <= 0 { return }
        let continues = previousPosition == position && previous?.machine == machine && (elapsed ?? .infinity) <= 5
        // Match the heart-rate recorder's spacing, while always retaining the first point of an interval.
        if continues, let elapsed, elapsed < 2 { return }
        let segment = (previous?.segment ?? -1) + (continues ? 0 : 1)
        samples.append(EchoPowerSample(date: date, machine: machine, watts: watts, segment: segment))
        previousPosition = position
    }
}
