import Foundation

/// The road the trainer acts out, and what it needs to know about you.
enum TrainerRoad {
    /// Tires on a good road.
    static let rolling = 0.004
    /// Air resistance of a rider on the hoods, in kg/m.
    static let drag = 0.51
    static let gravity = 9.81
    static let bikeKilograms = 9.0
    static let defaultRiderKilograms = 75.0
    /// The slopes this app ever asks for. A descent stays gentle, because a NEO turns its own wheel downhill.
    static let grades = -0.03...0.20
}

/// How a trainer takes its slope over Bluetooth.
enum TrainerSignal: String, CaseIterable, Hashable, Sendable {
    /// FE-C, which every Tacx NEO uses.
    case tacx
    /// The standard fitness machine service.
    case fitnessMachine
}

/// Decides what to send a trainer, and when. It has no Bluetooth in it: it's asked for the next message a few times
/// a second, and told what came back.
struct TrainerSteering: Sendable {
    enum Reply: Equatable, Sendable {
        /// Nothing heard yet. Not every trainer answers, so this alone isn't a fault.
        case none
        case accepted, refused
    }

    /// The least time between two slopes, so a trainer isn't flooded.
    static let interval: TimeInterval = 0.25
    /// A slope is sent again this often, in case one got lost.
    static let refresh: TimeInterval = 2
    /// How long to wait for the answer to a command before sending the next one.
    static let patience: TimeInterval = 1.5
    /// Changes smaller than this aren't worth a message.
    static let step = 0.0005

    let signal: TrainerSignal
    private(set) var reply = Reply.none
    /// The slope the trainer should be on.
    private(set) var grade = 0.0
    private var queue: [[UInt8]]
    private var sent: (grade: Double, time: TimeInterval)?
    /// The next slope comes from a shift, so it doesn't wait its turn.
    private var isUrgent = false
    /// The command an answer is due for.
    private var pending: (command: UInt8, time: TimeInterval)?
    private var hasAsked = false
    private var controlTries = 1

    init(signal: TrainerSignal, riderKilograms: Double = TrainerRoad.defaultRiderKilograms) {
        self.signal = signal
        switch signal {
        case .tacx: queue = [FitnessEquipment.rider(kilograms: riderKilograms), FitnessEquipment.wind()]
        case .fitnessMachine: queue = [FitnessMachineControl.takeControl, FitnessMachineControl.start]
        }
    }

    static func slope(_ grade: Double, signal: TrainerSignal) -> [UInt8] {
        switch signal {
        case .tacx: FitnessEquipment.slope(grade)
        case .fitnessMachine: FitnessMachineControl.slope(grade)
        }
    }

    /// Back to the flat. A slope stays on a trainer until the next one, so this is always the last thing it hears.
    var flat: [UInt8] { Self.slope(0, signal: signal) }

    /// - Parameter isUrgent: Skips the pause between two slopes, for a shift.
    mutating func set(grade: Double, isUrgent: Bool = false) {
        self.grade = grade.isFinite ? grade.clamped(to: TrainerRoad.grades) : 0
        if isUrgent { self.isUrgent = true }
    }

    /// The next message to write, or nil when there's nothing to say yet.
    mutating func next(at time: TimeInterval) -> [UInt8]? {
        if let pending {
            guard time - pending.time >= Self.patience else { return nil }
            self.pending = nil
        }
        if !queue.isEmpty { return send(queue.removeFirst(), at: time) }
        if let sent {
            let wait = time - sent.time, isSame = abs(sent.grade - grade) < Self.step
            guard wait >= Self.interval || (isUrgent && !isSame) else { return nil }
            if isSame {
                // The Tacx says what became of a slope only when it's asked.
                if signal == .tacx, reply == .none, !hasAsked {
                    hasAsked = true
                    return FitnessEquipment.request(FitnessEquipment.Page.answer)
                }
                guard wait >= Self.refresh else { return nil }
            }
        }
        sent = (grade, time)
        hasAsked = false
        isUrgent = false
        return send(Self.slope(grade, signal: signal), at: time)
    }

    private mutating func send(_ message: [UInt8], at time: TimeInterval) -> [UInt8] {
        if signal == .fitnessMachine, let command = message.first { pending = (command, time) }
        return message
    }

    /// The trainer's answer to a standard command.
    mutating func receive(_ answer: FitnessMachineControl.Answer) {
        if pending?.command == answer.command { pending = nil }
        if answer.needsControl, controlTries < 3 {
            controlTries += 1
            queue = [FitnessMachineControl.takeControl]
            sent = nil
        } else if answer.command == 0x11 {
            reply = answer.isDone ? .accepted : .refused
        }
    }

    /// The Tacx's answer to its last command.
    mutating func receive(page: UInt8, status: UInt8) {
        guard page == FitnessEquipment.Page.slope else { return }
        switch status {
        case 0: reply = .accepted
        case 1, 2, 3: reply = .refused
        default: break
        }
    }
}
