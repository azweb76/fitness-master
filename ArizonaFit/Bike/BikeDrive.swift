import Combine
import Foundation
import UIKit

/// The bike as one thing: the trainer, the handlebar's shifters and the gears between them.
/// Ask it for the road, and it keeps the trainer's resistance right for the gear you're in.
@MainActor
final class BikeDrive: ObservableObject {
    let trainer = SmartTrainer()
    let shifters = RideShifters()

    @Published private(set) var gears = VirtualGears()
    /// Shifts so far, and where the last one came from. A change of resistance shows beside it.
    @Published private(set) var shiftCount = 0

    /// The slope of the road you're on, as rise over run.
    var road = 0.0
    /// Your speed in the ride, in metres a second. Nil when there's no ride, only a test.
    var roadSpeed: Double?
    var haptics = true

    private var realGear = RealGear()
    private var eased = 0.0
    private var idle: TimeInterval = 0
    private var justShifted = false
    private(set) var riderKilograms = TrainerRoad.defaultRiderKilograms

    init() {
        shifters.onShift = { [weak self] in self?.shift($0) }
    }

    /// Connects to the devices used last, or finds them. Does nothing for one that's already there.
    func connect(profileID: UUID, riderKilograms: Double?) {
        if let riderKilograms, riderKilograms > 20 { self.riderKilograms = riderKilograms }
        trainer.connect(BikePairing(profileID: profileID, role: .trainer), riderKilograms: self.riderKilograms)
        shifters.connect(BikePairing(profileID: profileID, role: .shifters))
    }

    func disconnect() {
        trainer.disconnect()
        shifters.disconnect()
    }

    func shift(_ shift: Shift) {
        guard gears.shift(shift) else { return }
        shiftCount += 1
        justShifted = true
        if haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
    }

    /// Call this several times a second while riding.
    func update(_ dt: TimeInterval, at now: Date = Date()) {
        guard trainer.state == .connected else { return }
        let reading = trainer.reading.current(at: now)
        realGear.observe(cadence: reading.cadence, wheelSpeed: reading.speed, dt: dt)
        // Nobody pedaling: back to the flat, so the wheel can run down.
        idle = reading.watts < 5 && reading.cadence < 5 ? idle + dt : 0
        guard idle <= 3 else {
            eased = 0
            justShifted = false
            trainer.set(grade: 0)
            return
        }
        let wanted = TrainerRoad.trainerGrade(
            road: road, ratio: gears.ratio, realRatio: realGear.ratio, wheelSpeed: reading.speed, roadSpeed: roadSpeed,
            kilograms: riderKilograms + TrainerRoad.bikeKilograms)
        // A shift is felt at once. Everything else comes on smoothly, because the trainer's numbers jump a little.
        if justShifted { eased = wanted } else { eased.ease(to: wanted, over: 0.5, dt: dt) }
        justShifted = false
        trainer.set(grade: eased)
    }

    /// Nobody is riding: the trainer goes back to the flat until the next `update`.
    func rest() {
        eased = 0
        trainer.rest()
    }
}
