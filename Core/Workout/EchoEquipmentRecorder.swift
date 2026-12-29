import Foundation

struct EchoEquipmentSample: Codable, Hashable, Sendable {
    let date: Date
    let machine: RogueEchoMachine
    let position: WorkoutPosition
    let segment: Int
    let cadenceRPM: Double?
    let strokeRate: Double?
    let paceSecondsPer500Meters: Int?
}

struct EchoEquipmentRecorder {
    private(set) var samples: [EchoEquipmentSample]
    private var isContinuous = false

    init(samples: [EchoEquipmentSample] = []) { self.samples = samples }

    mutating func breakContinuity() { isContinuous = false }

    mutating func record(machine: RogueEchoMachine, position: WorkoutPosition, at date: Date,
                         cadenceRPM: Double?, strokeRate: Double?, paceSecondsPer500Meters: Int?) {
        let cadence = machine == .bike ? cadenceRPM.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } : nil
        let strokes = machine == .bike ? nil : strokeRate.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let pace = machine == .bike ? nil : paceSecondsPer500Meters.flatMap { $0 > 0 ? $0 : nil }
        guard cadence != nil || strokes != nil || pace != nil else { return }
        let previous = samples.last
        let elapsed = previous.map { date.timeIntervalSince($0.date) }
        if let elapsed, elapsed <= 0 { return }
        let continues = isContinuous && previous?.machine == machine && previous?.position == position
            && (elapsed ?? .infinity) <= EchoPowerRecorder.continuityLimit
        if continues, let elapsed, elapsed < 2 { return }
        let segment = (previous?.segment ?? -1) + (continues ? 0 : 1)
        samples.append(.init(date: date, machine: machine, position: position, segment: segment,
                             cadenceRPM: cadence, strokeRate: strokes, paceSecondsPer500Meters: pace))
        isContinuous = true
    }
}
