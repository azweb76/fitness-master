import Foundation
import XCTest
@testable import ArizonaFit

final class SmartTrainerTests: XCTestCase {
    // MARK: Tacx's signal

    func testTacxCommandsAreByteForByte() {
        // Flat road: 200% offset in hundredths is 20,000, or 0x4E20, and 0.004 in steps of 0.00005 is 80.
        XCTAssertEqual(FitnessEquipment.slope(0), [0xA4, 0x09, 0x4F, 0x05, 0x33, 0xFF, 0xFF, 0xFF, 0xFF, 0x20, 0x4E, 0x50, 0xEA])
        XCTAssertEqual(Array(FitnessEquipment.slope(0.03)[9...10]), [0x4C, 0x4F])
        XCTAssertEqual(Array(FitnessEquipment.slope(-0.02)[9...10]), [0x58, 0x4D])
        XCTAssertEqual(Array(FitnessEquipment.wind()[4...11]), [0x32, 0xFF, 0xFF, 0xFF, 0xFF, 51, 127, 100])
        // 80 kg is 8,000 hundredths, and a 9 kg bike is 180 steps of 0.05.
        XCTAssertEqual(Array(FitnessEquipment.rider(kilograms: 80)[4...11]), [0x37, 0x40, 0x1F, 0xFF, 0x40, 0x0B, 70, 0])
        XCTAssertEqual(Array(FitnessEquipment.request(71)[4...11]), [0x46, 0xFF, 0xFF, 0xFF, 0xFF, 0x80, 71, 1])
        for message in [FitnessEquipment.slope(0.1), FitnessEquipment.wind(), FitnessEquipment.rider(kilograms: 71.4)] {
            XCTAssertEqual(message.count, 13)
            XCTAssertEqual(message.reduce(0, ^), 0, "The check byte cancels everything before it")
        }
    }

    func testTacxReportsGiveSpeedWattsAndCadence() {
        let speed = FitnessEquipment.message([0x10, 25, 40, 12, 0x40, 0x1F, 0xFF, 0x34])
        let effort = FitnessEquipment.message([0x99, 7, 88, 0, 0, 0x2C, 0x61, 0x30])
        let answer = FitnessEquipment.message([0x47, 0x33, 1, 0, 0xFF, 0x20, 0x4E, 0x50])
        XCTAssertEqual(FitnessEquipment.reports(in: speed), [.speed(8)])
        XCTAssertEqual(FitnessEquipment.reports(in: effort), [.effort(watts: 300, cadence: 88)])
        XCTAssertEqual(FitnessEquipment.reports(in: speed + effort + answer),
                       [.speed(8), .effort(watts: 300, cadence: 88), .answer(page: 51, status: 0)])
        XCTAssertEqual(FitnessEquipment.reports(in: FitnessEquipment.message([0x19, 1, 0xFF, 0, 0, 0xFF, 0x0F, 0])), [.effort(watts: nil, cadence: nil)])
        XCTAssertEqual(FitnessEquipment.reports(in: []), [])
        XCTAssertEqual(FitnessEquipment.reports(in: Array(speed.prefix(9))), [])
        XCTAssertEqual(FitnessEquipment.reports(in: [0xA4, 0xA4] + speed), [.speed(8)], "A stray byte doesn't hide the message after it")
    }

    // MARK: The standard signal

    func testFitnessMachineCommandsAndAnswers() {
        XCTAssertEqual(FitnessMachineControl.slope(0.05), [0x11, 0, 0, 0xF4, 0x01, 40, 51])
        XCTAssertEqual(FitnessMachineControl.slope(-0.01), [0x11, 0, 0, 0x9C, 0xFF, 40, 51])
        XCTAssertEqual(FitnessMachineControl.Answer([0x80, 0x11, 1])?.isDone, true)
        XCTAssertEqual(FitnessMachineControl.Answer([0x80, 0x11, 5])?.needsControl, true)
        XCTAssertNil(FitnessMachineControl.Answer([0x11, 1]))
        XCTAssertEqual(FitnessMachineControl.takesSlope(features: [0, 0, 0, 0, 0, 0x20, 0, 0]), true)
        XCTAssertEqual(FitnessMachineControl.takesSlope(features: [0, 0, 0, 0, 0xFF, 0, 0, 0]), false)
        XCTAssertNil(FitnessMachineControl.takesSlope(features: []))
        XCTAssertEqual(CyclingPower.watts([0, 0, 0xFA, 0]), 250)
    }

    // MARK: What's sent, and when

    func testTacxHearsYourWeightFirstAndEverySlopeAfterThat() {
        var steering = TrainerSteering(signal: .tacx, riderKilograms: 80)
        XCTAssertEqual(steering.next(at: 0), FitnessEquipment.rider(kilograms: 80))
        XCTAssertEqual(steering.next(at: 0.25), FitnessEquipment.wind())
        XCTAssertEqual(steering.next(at: 0.5), FitnessEquipment.slope(0))
        XCTAssertNil(steering.next(at: 0.6))
        XCTAssertEqual(steering.next(at: 0.75), FitnessEquipment.request(71))
        steering.receive(page: 51, status: 0)
        XCTAssertEqual(steering.reply, .accepted)
        XCTAssertNil(steering.next(at: 1))
        steering.set(grade: 0.04)
        XCTAssertEqual(steering.next(at: 1.25), FitnessEquipment.slope(0.04))
        steering.set(grade: 0.0402)
        XCTAssertNil(steering.next(at: 1.5), "Too small to feel")
        XCTAssertEqual(steering.next(at: 3.3), FitnessEquipment.slope(0.0402), "Sent again in case one got lost")
        XCTAssertEqual(steering.flat, FitnessEquipment.slope(0))
    }

    func testFitnessMachineWaitsForEachAnswer() {
        var steering = TrainerSteering(signal: .fitnessMachine)
        XCTAssertEqual(steering.next(at: 0), [0x00])
        XCTAssertNil(steering.next(at: 0.5))
        steering.receive(FitnessMachineControl.Answer([0x80, 0x00, 1])!)
        XCTAssertEqual(steering.next(at: 0.6), [0x07])
        XCTAssertEqual(steering.next(at: 2.2), FitnessMachineControl.slope(0), "An answer that never comes doesn't stop it")
        steering.receive(FitnessMachineControl.Answer([0x80, 0x11, 5])!)
        XCTAssertEqual(steering.reply, .none)
        XCTAssertEqual(steering.next(at: 2.3), [0x00], "Asks for control again")
        steering.receive(FitnessMachineControl.Answer([0x80, 0x00, 1])!)
        XCTAssertEqual(steering.next(at: 2.4), FitnessMachineControl.slope(0))
        steering.receive(FitnessMachineControl.Answer([0x80, 0x11, 1])!)
        XCTAssertEqual(steering.reply, .accepted)
    }

    func testAShiftDoesNotWaitItsTurn() {
        var tacx = TrainerSteering(signal: .tacx)
        _ = tacx.next(at: 0)
        _ = tacx.next(at: 0.1)
        XCTAssertEqual(tacx.next(at: 0.2), FitnessEquipment.slope(0))
        tacx.set(grade: 0.04, isUrgent: true)
        XCTAssertEqual(tacx.next(at: 0.21), FitnessEquipment.slope(0.04))
        tacx.set(grade: 0.05)
        XCTAssertNil(tacx.next(at: 0.3), "Only the shift skips the pause")
        XCTAssertEqual(tacx.next(at: 0.5), FitnessEquipment.slope(0.05))

        var standard = TrainerSteering(signal: .fitnessMachine)
        _ = standard.next(at: 0)
        standard.receive(FitnessMachineControl.Answer([0x80, 0x00, 1])!)
        _ = standard.next(at: 0.1)
        standard.receive(FitnessMachineControl.Answer([0x80, 0x07, 1])!)
        XCTAssertEqual(standard.next(at: 0.2), FitnessMachineControl.slope(0))
        standard.set(grade: 0.04, isUrgent: true)
        XCTAssertNil(standard.next(at: 0.21), "One command at a time")
        standard.receive(FitnessMachineControl.Answer([0x80, 0x11, 1])!)
        XCTAssertEqual(standard.next(at: 0.22), FitnessMachineControl.slope(0.04))
    }

    func testSlopesStayInRange() {
        var steering = TrainerSteering(signal: .tacx)
        steering.set(grade: 0.6)
        XCTAssertEqual(steering.grade, 0.20)
        steering.set(grade: -0.3)
        XCTAssertEqual(steering.grade, -0.03)
        steering.set(grade: .nan)
        XCTAssertEqual(steering.grade, 0)
    }

    // MARK: Gears

    func testGearsStopAtBothEnds() {
        var gears = VirtualGears()
        XCTAssertEqual(gears.number, 12)
        XCTAssertEqual(gears.ratio, 2.40)
        XCTAssertTrue(gears.shift(.harder))
        XCTAssertEqual(gears.number, 13)
        for _ in 0..<40 { gears.shift(.harder) }
        XCTAssertEqual(gears.number, 24)
        XCTAssertFalse(gears.shift(.harder))
        for _ in 0..<40 { gears.shift(.easier) }
        XCTAssertEqual(gears.number, 1)
        XCTAssertFalse(gears.shift(.easier))
    }

    /// Newtons a trainer makes when it's told a slope, by the same sum the trainer does.
    private func trainerForce(_ grade: Double, wheelSpeed: Double, kilograms: Double) -> Double {
        kilograms * TrainerRoad.gravity * (grade + TrainerRoad.rolling) + 0.5 * TrainerRoad.drag * wheelSpeed * wheelSpeed
    }

    func testTheRealGearNeedsNoHelp() {
        // Pedaling at 80 a minute in a real gear of 3, with the virtual gear on 3 too: the trainer's slope is the road's slope.
        let wheel = 80.0 / 60 * 3 * TrainerRoad.wheelMetres
        XCTAssertEqual(TrainerRoad.trainerGrade(road: 0.05, ratio: 3, realRatio: 3, wheelSpeed: wheel, kilograms: 84), 0.05, accuracy: 0.0001)
    }

    func testEveryShiftUpIsHarderAndTheWorkAddsUp() {
        let real = 2.4286, wheel = 70.0 / 60 * real * TrainerRoad.wheelMetres
        var last = 0.0
        for ratio in VirtualGears.ratios {
            let grade = TrainerRoad.trainerGrade(road: 0.02, ratio: ratio, realRatio: real, wheelSpeed: wheel, kilograms: 84)
            let watts = trainerForce(grade, wheelSpeed: wheel, kilograms: 84) * wheel
            XCTAssertGreaterThan(watts, last)
            last = watts
            // The watts are those of the road at the gear's own speed.
            let speed = 70.0 / 60 * ratio * TrainerRoad.wheelMetres
            let road = trainerForce(0.02, wheelSpeed: speed, kilograms: 84) * speed
            XCTAssertEqual(watts, road, accuracy: 0.5)
        }
    }

    func testGearOneIsLightAtAnyCadence() {
        let real = 2.4286
        for cadence in [60.0, 80, 100] {
            let wheel = cadence / 60 * real * TrainerRoad.wheelMetres
            func force(_ ratio: Double) -> Double {
                trainerForce(TrainerRoad.trainerGrade(road: 0.02, ratio: ratio, realRatio: real, wheelSpeed: wheel, kilograms: 84), wheelSpeed: wheel, kilograms: 84)
            }
            // 0.75 was the easiest gear before.
            XCTAssertLessThan(force(VirtualGears.ratios[0]), force(0.75) * 0.7)
        }
    }

    func testTheResistanceLevelScalesTheForce() {
        let wheel = 6.0
        func force(_ resistance: Int) -> Double {
            trainerForce(TrainerRoad.trainerGrade(road: 0.02, ratio: 2.4, realRatio: 2.4286, wheelSpeed: wheel, kilograms: 84, resistance: resistance),
                         wheelSpeed: wheel, kilograms: 84)
        }
        XCTAssertEqual(force(50), force(100) / 2, accuracy: 0.01)
        XCTAssertEqual(force(150), force(100) * 1.5, accuracy: 0.01)
    }

    func testAShiftKicksTheWayYouShifted() {
        XCTAssertEqual(ShiftKick.force(20, after: nil), 20)
        XCTAssertEqual(ShiftKick.force(20, after: .harder), 30)
        XCTAssertEqual(ShiftKick.force(20, after: .easier), 10)
        XCTAssertEqual(ShiftKick.force(100, after: .harder), 120, "Never a jolt")
        XCTAssertEqual(ShiftKick.force(4, after: .harder), 9, "Enough to notice")
        XCTAssertEqual(ShiftKick.force(4, after: .easier), 0, "Never pushes the wheel")
    }

    func testTheTrainerNeverDrivesItsOwnWheel() {
        for road in [-0.2, -0.08, -0.03, 0] {
            for wheel in stride(from: 0.0, through: 14, by: 0.5) {
                for ratio in [0.5, 2.4, 5.49] {
                    let grade = TrainerRoad.trainerGrade(road: road, ratio: ratio, realRatio: 3, wheelSpeed: wheel, kilograms: 84)
                    XCTAssertGreaterThanOrEqual(trainerForce(grade, wheelSpeed: wheel, kilograms: 84), -0.001)
                }
            }
        }
        XCTAssertEqual(TrainerRoad.trainerGrade(road: .nan, ratio: 2, realRatio: 3, wheelSpeed: 5, kilograms: 84), 0)
    }

    func testTheRealGearIsFoundFromYourPedaling() {
        var gear = RealGear()
        for _ in 0..<200 { gear.observe(cadence: 75, wheelSpeed: 75.0 / 60 * 2.4286 * TrainerRoad.wheelMetres, dt: 0.1) }
        XCTAssertEqual(gear.ratio, 2.4286, accuracy: 0.01)
        for _ in 0..<200 { gear.observe(cadence: 0, wheelSpeed: 6, dt: 0.1) }
        XCTAssertEqual(gear.ratio, 2.4286, accuracy: 0.01, "Coasting changes nothing")
    }

    // MARK: Zwift Ride buttons

    /// A key message with these buttons held. On the wire a bit is 0 while its button is down.
    private func keys(_ held: UInt32) -> [UInt8] {
        var map = ~held, bytes: [UInt8] = [0x23, 0x08]
        while map >= 0x80 {
            bytes.append(UInt8(map & 0x7F) | 0x80)
            map >>= 7
        }
        // The levers follow the buttons.
        return bytes + [UInt8(map), 0x12, 0x06, 0x0A, 0x04, 0x08, 0x00, 0x10, 0x00]
    }

    func testShiftersShiftOncePerPress() {
        var frame = RideShifterReader()
        XCTAssertEqual(frame.take(keys(0)), [])
        XCTAssertEqual(frame.take(keys(0x1000)), [.harder])
        XCTAssertEqual(frame.take(keys(0x1000)), [], "Still held")
        XCTAssertEqual(frame.take(keys(0)), [])
        XCTAssertEqual(frame.take(keys(0x2000)), [.harder])
        XCTAssertEqual(frame.take(keys(0x0100)), [.easier])
        XCTAssertEqual(frame.take(keys(0x0300)), [.easier], "The second left button")
        XCTAssertEqual(frame.held, 0x0300)
        XCTAssertEqual(frame.take(keys(0x0010)), [], "A button that isn't a shifter")
    }

    func testRealMessageFromTheProtocolNotes() {
        // Published example: only the left arrow is down.
        let bytes: [UInt8] = [0x23, 0x08, 0xFE, 0xFF, 0xFF, 0xFF, 0x0F, 0x12, 0x18, 0x0A, 0x04, 0x08, 0x00, 0x10, 0x00, 0x0A, 0x04, 0x08, 0x01, 0x10, 0x00,
                              0x0A, 0x04, 0x08, 0x02, 0x10, 0x00, 0x0A, 0x04, 0x08, 0x03, 0x10, 0x00]
        XCTAssertEqual(RideShifterReader.heldButtons(bytes), 1)
        var frame = RideShifterReader()
        XCTAssertEqual(frame.take(bytes), [])
        XCTAssertEqual(frame.take([0x15]), [], "Sent while nothing happens")
        XCTAssertEqual(frame.take([0x23, 0x08, 0xFE]), [], "Cut off")
        XCTAssertEqual(frame.take([]), [])
        XCTAssertTrue(RideShifterReader.isHello(Array("RideOn".utf8) + [1, 3]))
        XCTAssertFalse(RideShifterReader.isHello(bytes))
    }

    func testSidesOfTheFrame() {
        XCTAssertEqual(RideShifterReader.side(manufacturerData: [0x4A, 0x09, 0x08, 0x12, 0x34]), .left)
        XCTAssertEqual(RideShifterReader.side(manufacturerData: [0x4A, 0x09, 0x07, 0x12, 0x34]), .right)
        XCTAssertNil(RideShifterReader.side(manufacturerData: [0x4A, 0x09, 0x09, 0x12, 0x34]), "A Click")
        XCTAssertNil(RideShifterReader.side(manufacturerData: [0x4C, 0x00, 0x08]))
    }

    // MARK: Remembered devices

    func testTheResistanceLevelIsRememberedPerPerson() throws {
        let suite = "BikeResistanceTests", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let person = UUID()
        XCTAssertEqual(BikeResistance.saved(for: person, in: defaults), 100)
        BikeResistance.save(70, for: person, in: defaults)
        XCTAssertEqual(BikeResistance.saved(for: person, in: defaults), 70)
        XCTAssertEqual(BikeResistance.saved(for: UUID(), in: defaults), 100)
        BikeResistance.save(900, for: person, in: defaults)
        XCTAssertEqual(BikeResistance.saved(for: person, in: defaults), 150)
    }

    func testDevicesAreRememberedPerPersonAndRole() throws {
        let suite = "SmartTrainerTests", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let person = UUID(), trainer = BikePairing(profileID: person, role: .trainer), shifters = BikePairing(profileID: person, role: .shifters)
        let device = BluetoothFitnessMachine.Device(id: UUID(), name: "Trainer")
        trainer.save(device, in: defaults)
        XCTAssertEqual(trainer.device(in: defaults)?.id, device.id)
        XCTAssertNil(shifters.device(in: defaults))
        XCTAssertNil(BikePairing(profileID: UUID(), role: .trainer).device(in: defaults))
        trainer.forget(in: defaults)
        XCTAssertNil(trainer.device(in: defaults))
    }
}
