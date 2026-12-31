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
    /// How hard the gears are. Saved for each person.
    @Published var calibration = BikeCalibration() {
        didSet { if let profileID, calibration != oldValue { calibration.save(for: profileID) } }
    }

    /// The heart rates it keeps you in by shifting by itself. Nil when you do the shifting.
    @Published private(set) var heldZone: HeartRateRange?
    /// Does that. It changes many times a second, so it isn't published.
    private(set) var zoneShifter: ZoneShifter?
    /// The latest heart rate, and when it was read.
    var heartRate: () -> HeartRateSample? = { nil }

    /// The slope of the road you're on, as rise over run.
    var road = 0.0
    var haptics = true

    private var realGear = RealGear()
    private var eased = 0.0
    private var idle: TimeInterval = 0
    /// The last shift, while its kick lasts.
    private var fresh: (shift: Shift, left: TimeInterval)?
    /// Someone is pedaling and the road counts. A shift at any other time only changes the gear.
    private var isRiding = false
    private var profileID: UUID?
    private let tap = UIImpactFeedbackGenerator(style: .rigid)
    private(set) var riderKilograms = TrainerRoad.defaultRiderKilograms

    init() {
        shifters.onShift = { [weak self] in self?.shift($0) }
    }

    /// Connects to the devices used last, or finds them. Does nothing for one that's already there.
    func connect(profileID: UUID, riderKilograms: Double?) {
        if let riderKilograms, riderKilograms > 20 { self.riderKilograms = riderKilograms }
        if self.profileID != profileID {
            self.profileID = nil
            calibration = .saved(for: profileID)
            self.profileID = profileID
        }
        trainer.connect(BikePairing(profileID: profileID, role: .trainer), riderKilograms: self.riderKilograms)
        shifters.connect(BikePairing(profileID: profileID, role: .shifters))
    }

    func disconnect() {
        stop()
        trainer.disconnect()
        shifters.disconnect()
    }

    /// Keeps your heart rate in a zone from now on, or stops doing that.
    func hold(_ zone: HeartRateRange?) {
        zoneShifter = zone.map(ZoneShifter.init)
        heldZone = zone
    }

    /// Someone pressed a shifter.
    func shift(_ shift: Shift) {
        change(shift)
        zoneShifter?.tookOver(shift, gear: gears.number)
    }

    private func change(_ shift: Shift) {
        guard gears.shift(shift) else { return }
        shiftCount += 1
        if isRiding {
            // Straight to the trainer: waiting for the next update would only add delay.
            fresh = (shift, ShiftKick.duration)
            jump(trainer.reading.current(at: Date()).speed)
        }
        if haptics {
            shifters.buzz()
            tap.impactOccurred()
            tap.prepare()
        }
    }

    /// Call this several times a second while riding.
    func update(_ dt: TimeInterval, at now: Date = Date()) {
        guard trainer.state == .connected else { return }
        let reading = trainer.reading.current(at: now)
        realGear.observe(cadence: reading.cadence, wheelSpeed: reading.speed, dt: dt)
        if let shift = zoneShifter?.step(dt, heartRate: heartRate(), cadence: reading.cadence, gear: gears.number, now: now) { change(shift) }
        // Nobody pedaling: back to the flat, so the wheel can run down.
        idle = reading.watts < 5 && reading.cadence < 5 ? idle + dt : 0
        guard idle <= 3 else {
            stop()
            trainer.set(grade: 0)
            return
        }
        isRiding = true
        if let left = fresh?.left {
            fresh?.left = left - dt
            if left <= dt {
                // The kick is over: on to the gear's own resistance, just as quickly.
                fresh = nil
                return jump(reading.speed)
            }
        }
        // A shift is felt at once. Everything else comes on smoothly, because the trainer's numbers jump a little.
        eased.ease(to: wantedGrade(reading.speed), over: 0.5, dt: dt)
        trainer.set(grade: eased)
    }

    /// Nobody is riding: the trainer goes back to the flat until the next `update`.
    func rest() {
        stop()
        trainer.rest()
    }

    private func stop() {
        eased = 0
        fresh = nil
        isRiding = false
    }

    private func jump(_ wheelSpeed: Double) {
        eased = wantedGrade(wheelSpeed)
        trainer.set(grade: eased, isUrgent: true)
    }

    private func wantedGrade(_ wheelSpeed: Double) -> Double {
        TrainerRoad.trainerGrade(
            road: road, gear: gears.number, realRatio: realGear.ratio, wheelSpeed: wheelSpeed,
            kilograms: riderKilograms + TrainerRoad.bikeKilograms, calibration: calibration, shift: fresh?.shift)
    }

    /// The watts a gear asks for on this road at a cadence.
    func watts(gear: Int, cadence: Double) -> Double {
        let wheelSpeed = cadence / 60 * realGear.ratio * TrainerRoad.wheelMetres
        return wheelSpeed * TrainerRoad.trainerForce(
            road: road, gear: gear, realRatio: realGear.ratio, wheelSpeed: wheelSpeed,
            kilograms: riderKilograms + TrainerRoad.bikeKilograms, calibration: calibration)
    }
}
