import Foundation
import XCTest
@testable import ArizonaFit

final class ZoneShifterTests: XCTestCase {
    private let zone = HeartRateRange(low: 108, high: 126)

    /// A rider whose heart rate follows their watts, slowly and late, as a real one does.
    private struct Rider {
        /// Beats for each watt, the heart rate of turning the pedals with no load, and how slowly it follows.
        var gain = 0.33, base = 80.0, lag = 45.0
        var cadence = 80.0
        /// Beats a minute it creeps up by over an hour at the same watts.
        var drift = 0.0
        var heart = 72.0
        private var delayed: [Double] = []

        init(gain: Double = 0.33, base: Double = 80, lag: Double = 45, cadence: Double = 80, drift: Double = 0) {
            (self.gain, self.base, self.lag, self.cadence, self.drift) = (gain, base, lag, cadence, drift)
        }

        func watts(gear: Int) -> Double {
            let wheel = cadence / 60 * 2.4286 * TrainerRoad.wheelMetres
            return wheel * TrainerRoad.trainerForce(road: 0.02, gear: gear, realRatio: 2.4286, wheelSpeed: wheel, kilograms: 84)
        }

        mutating func ride(gear: Int, dt: Double, at time: Double) {
            delayed.append(cadence < 20 ? 72 : base + gain * watts(gear: gear) + drift * time / 3600)
            // The heart hears about it 10 seconds later.
            let goal = delayed.count > Int(10 / dt) ? delayed.removeFirst() : 72
            heart += (goal - heart) * (1 - exp(-dt / lag))
        }
    }

    private struct Ride {
        var gears = VirtualGears(), shifter: ZoneShifter, rider: Rider
        var time = 0.0, highest = 0.0, reached: Double?, sample: HeartRateSample?

        /// - Parameter every: Seconds between heart rates. A watch sends one about every 5.
        mutating func go(_ seconds: Double, every: Double = 5, signal: Bool = true) {
            let end = time + seconds, dt = 0.25
            while time < end {
                rider.ride(gear: gears.number, dt: dt, at: time)
                let now = Date(timeIntervalSinceReferenceDate: time)
                if signal, sample.map({ now.timeIntervalSince($0.date) >= every }) ?? true {
                    // Sensors wobble by a beat or two.
                    sample = HeartRateSample(date: now, bpm: rider.heart + 1.5 * sin(time * 1.7))
                }
                if let shift = shifter.step(dt, heartRate: sample, cadence: rider.cadence, gear: gears.number, now: now) { gears.shift(shift) }
                highest = max(highest, rider.heart)
                if reached == nil, rider.heart >= Double(shifter.zone.low) { reached = time }
                time += dt
            }
        }
    }

    func testRidersSettleInTheZoneAndStayThere() {
        // From very fit to just starting, slow hearts and quick ones, watch and strap.
        for gain in [0.22, 0.33, 0.5] {
            for lag in [30.0, 45, 65] {
                for every in [1.0, 5] {
                    var ride = Ride(shifter: ZoneShifter(zone: zone), rider: Rider(gain: gain, lag: lag, drift: 8))
                    ride.go(30 * 60, every: every)
                    let who = "gain \(gain) lag \(lag) every \(every): reached \(ride.reached ?? -1), highest \(ride.highest), share \(ride.shifter.share ?? 0), shifts \(ride.shifter.shifts), gear \(ride.gears.number)"
                    XCTAssertLessThan(ride.reached ?? .infinity, 10 * 60, who)
                    // The start gear alone is far too much for the last rider, so it takes them a moment longer.
                    XCTAssertLessThan(ride.highest, 126 + (gain == 0.5 ? 9 : 2), "Doesn't shoot past: \(who)")
                    XCTAssertGreaterThan(ride.shifter.share ?? 0, 0.9, who)
                    XCTAssertLessThan(ride.shifter.shifts, 12, "Doesn't hunt: \(who)")
                }
            }
        }
    }

    func testAFitRiderIsBroughtUpOneGearAtATime() {
        var ride = Ride(shifter: ZoneShifter(zone: HeartRateRange(low: 122, high: 140)), rider: Rider(gain: 0.24, base: 70))
        ride.go(120)
        XCTAssertLessThanOrEqual(ride.gears.number, VirtualGears.start + 2, "No hurry")
        ride.go(20 * 60)
        XCTAssertEqual(ride.shifter.status, .inZone)
        XCTAssertGreaterThan(ride.gears.number, VirtualGears.start + 1)
        XCTAssertLessThan(ride.highest, 142)
    }

    func testAnOldHeartRateNeverShifts() {
        var ride = Ride(shifter: ZoneShifter(zone: HeartRateRange(low: 170, high: 185)), rider: Rider())
        ride.go(100)
        XCTAssertGreaterThan(ride.shifter.shifts, 0, "It was on its way up")
        ride.go(ZoneShifter.staleAfter, signal: false)
        let gear = ride.gears.number, shifts = ride.shifter.shifts
        ride.go(10 * 60, signal: false)
        XCTAssertEqual(ride.shifter.status, .noHeartRate)
        XCTAssertEqual(ride.gears.number, gear)
        XCTAssertEqual(ride.shifter.shifts, shifts)
        // It takes a good look before it goes on.
        ride.go(20)
        XCTAssertEqual(ride.gears.number, gear)
        ride.go(60)
        XCTAssertGreaterThan(ride.gears.number, gear)
    }

    func testStandingStillOrGrindingGetsNoHarderGear() {
        var ride = Ride(shifter: ZoneShifter(zone: zone), rider: Rider())
        ride.go(10 * 60)
        let gear = ride.gears.number
        ride.rider.cadence = 0
        ride.go(5 * 60)
        XCTAssertEqual(ride.shifter.status, .notPedaling)
        XCTAssertEqual(ride.gears.number, gear)
        ride.rider.cadence = 45
        ride.go(5 * 60)
        XCTAssertLessThanOrEqual(ride.gears.number, gear)
        XCTAssertEqual(ride.shifter.status, .slowPedals)
    }

    func testAChangeOfCadenceIsMadeUpFor() {
        var ride = Ride(shifter: ZoneShifter(zone: zone), rider: Rider())
        ride.go(10 * 60)
        for cadence in [95.0, 68] {
            ride.rider.cadence = cadence
            ride.go(5 * 60)
            XCTAssertTrue((106...128).contains(ride.rider.heart), "\(ride.rider.heart) at \(cadence)")
        }
    }

    func testYourOwnShiftsCount() {
        var ride = Ride(shifter: ZoneShifter(zone: HeartRateRange(low: 150, high: 165)), rider: Rider())
        ride.gears.shift(.easier)
        ride.shifter.tookOver(.easier, gear: ride.gears.number)
        ride.go(10 * 60)
        XCTAssertEqual(ride.gears.number, VirtualGears.start - 1, "Not back into the gear you left")
        ride.gears.shift(.harder)
        ride.shifter.tookOver(.harder, gear: ride.gears.number)
        ride.go(30)
        XCTAssertEqual(ride.gears.number, VirtualGears.start)
    }
}
