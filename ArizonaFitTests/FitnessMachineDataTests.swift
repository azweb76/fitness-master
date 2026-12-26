import Foundation
import XCTest
@testable import ArizonaFit

final class FitnessMachineDataTests: XCTestCase {
    func testEchoPowerKeepsGapsAndWorkoutIntervalsSeparate() {
        let start = Date(timeIntervalSince1970: 100)
        let first = WorkoutPosition(block: 0, set: 0)
        let second = WorkoutPosition(block: 0, set: 1)
        var recorder = EchoPowerRecorder()
        recorder.record(watts: 100, machine: .bike, position: first, at: start)
        recorder.record(watts: 111, machine: .bike, position: first, at: start + 1)
        recorder.record(watts: 125, machine: .bike, position: first, at: start + 2)
        recorder.record(watts: 0, machine: .bike, position: second, at: start + 3)
        recorder.record(watts: -1, machine: .bike, position: second, at: start + 4)
        recorder.record(watts: 155, machine: .bike, position: second, at: start + 10)
        recorder.breakContinuity()
        recorder.record(watts: 170, machine: .bike, position: second, at: start + 11)

        var resumed = EchoPowerRecorder(samples: recorder.samples)
        resumed.record(watts: 180, machine: .bike, position: second, at: start + 12)
        XCTAssertEqual(resumed.samples.map(\.watts), [100, 125, 0, 155, 170, 180])
        XCTAssertEqual(resumed.samples.map(\.segment), [0, 0, 1, 2, 3, 4])
    }

    func testBikeDataUsesBikeFieldOffsets() throws {
        let packet = try XCTUnwrap(FitnessMachineData.Packet(Data([
            0x54, 0x01, 0xC4, 0x09, 0xB5, 0x00, 0x34, 0x12, 0x00, 0x2C, 0x01,
            0x26, 0x00, 0xFF, 0xFF, 0xFF,
        ]), machine: .bike))
        XCTAssertEqual(packet.metrics.speedKilometersPerHour, 25)
        XCTAssertEqual(packet.metrics.cadenceRPM, 90.5)
        XCTAssertEqual(packet.metrics.distanceMeters, 4660)
        XCTAssertEqual(packet.metrics.powerWatts, 300)
        XCTAssertEqual(packet.metrics.energyKilocalories, 38)
    }

    func testRowerAndSkiDataCanSplitAcrossNotifications() throws {
        for machine in [RogueEchoMachine.ski, .rower] {
            let first = try XCTUnwrap(FitnessMachineData.Packet(Data([
                0x25, 0x00, 0x34, 0x12, 0x00, 0x2C, 0x01,
            ]), machine: machine))
            let final = try XCTUnwrap(FitnessMachineData.Packet(Data([
                0x08, 0x01, 0x3D, 0xB3, 0x00, 0x78, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
            ]), machine: machine))
            XCTAssertTrue(first.hasMoreData)
            XCTAssertFalse(final.hasMoreData)
            var merged = first.metrics
            merged.merge(final.metrics)
            XCTAssertEqual(merged.strokesPerMinute, 30.5)
            XCTAssertEqual(merged.distanceMeters, 4660)
            XCTAssertEqual(merged.powerWatts, 300)
            XCTAssertEqual(merged.paceSecondsPer500Meters, 120)
            XCTAssertNil(merged.energyKilocalories)
            XCTAssertNil(FitnessMachineData.Packet(Data([0x00, 0x00, 0x3D, 0xB3]), machine: machine))
        }
    }

    func testRememberedMonitorIsScopedToTheProfileLocationAndMachine() throws {
        let suite = "FitnessMachineDataTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profileID = UUID()
        let device = BluetoothFitnessMachine.Device(id: UUID(), name: "Echo Bike")
        let pairing = RogueEchoPairing(profileID: profileID, locationID: "gym", machine: .bike)
        pairing.save(device, in: defaults)
        XCTAssertEqual(pairing.device(in: defaults)?.id, device.id)
        XCTAssertNil(RogueEchoPairing(profileID: profileID, locationID: "home", machine: .bike).device(in: defaults))
        XCTAssertNil(RogueEchoPairing(profileID: profileID, locationID: "gym", machine: .rower).device(in: defaults))
        XCTAssertNil(RogueEchoPairing(profileID: UUID(), locationID: "gym", machine: .bike).device(in: defaults))
        pairing.forget(in: defaults)
        XCTAssertNil(pairing.device(in: defaults))
    }
}
