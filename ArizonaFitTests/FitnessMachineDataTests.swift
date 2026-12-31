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
        XCTAssertTrue(EchoWorkoutTrace(power: resumed.samples, heartRate: []).hasPowerGap)
        XCTAssertFalse(EchoWorkoutTrace(power: Array(resumed.samples.prefix(3)), heartRate: []).hasPowerGap)
    }

    func testEquipmentHistoryKeepsBikeCadenceSeparateFromRowerMetrics() throws {
        let start = Date(timeIntervalSince1970: 100)
        let bike = WorkoutPosition(block: 0, set: 0)
        let rower = WorkoutPosition(block: 1, set: 0)
        var recorder = EchoEquipmentRecorder()
        recorder.record(machine: .bike, position: bike, at: start + 1, cadenceRPM: 70, strokeRate: nil, paceSecondsPer500Meters: nil)
        recorder.record(machine: .bike, position: bike, at: start + 2, cadenceRPM: 71, strokeRate: nil, paceSecondsPer500Meters: nil)
        recorder.record(machine: .bike, position: bike, at: start + 3, cadenceRPM: 74, strokeRate: nil, paceSecondsPer500Meters: nil)
        recorder.record(machine: .rower, position: rower, at: start + 12, cadenceRPM: nil, strokeRate: 24, paceSecondsPer500Meters: 125)
        recorder.breakContinuity()
        recorder.record(machine: .rower, position: rower, at: start + 14, cadenceRPM: nil, strokeRate: 26, paceSecondsPer500Meters: 120)

        let plan = WorkoutPlan(title: "Bike and row", blocks: [
            PlannedBlock("echo-airbike", sets: [PlannedSet(.duration(seconds: 10))]),
            PlannedBlock("echo-rower", sets: [PlannedSet(.duration(seconds: 10))]),
        ])
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        engine.tick(now: start + 10)
        engine.tick(now: start + 20)
        let trace = EchoWorkoutTrace(power: [], heartRate: [], equipment: recorder.samples)
        let workout = CompletedWorkout(kind: .cardio, title: plan.title, summary: try XCTUnwrap(engine.summary),
                                       log: engine.log, echoTrace: trace)
        let stats = CardioExerciseHistory.summarize(workout: workout, healthSamples: [], maxHeartRate: nil)
        XCTAssertEqual(stats["echo-airbike"]?.equipmentSamples.compactMap(\.cadenceRPM), [70, 74])
        XCTAssertEqual(stats["echo-rower"]?.equipmentSamples.compactMap(\.strokeRate), [24, 26])
        XCTAssertEqual(stats["echo-rower"]?.equipmentSamples.compactMap(\.paceSecondsPer500Meters), [125, 120])
        XCTAssertEqual(stats["echo-rower"]?.equipmentSamples.map(\.segment), [1, 2])
        XCTAssertNil(stats["echo-rower"]?.score)
        let oldTrace = Data(#"{"power":[],"heartRate":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(EchoWorkoutTrace.self, from: oldTrace).equipment)
    }

    func testCardioExerciseHistoryKeepsPowerAndHeartRateSeparateByExercise() throws {
        let start = Date(timeIntervalSince1970: 100)
        let plan = WorkoutPlan(title: "Cardio", blocks: [
            PlannedBlock("echo-airbike", sets: [PlannedSet(.duration(seconds: 30))]),
            PlannedBlock("echo-rower", sets: [PlannedSet(.duration(seconds: 30))]),
        ])
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        engine.pause(at: start + 10)
        engine.resume(at: start + 20)
        engine.tick(now: start + 40)
        engine.tick(now: start + 70)
        let oldPower = Data(#"{"date":0,"machine":"rower","watts":90,"segment":1}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(EchoPowerSample.self, from: oldPower).position)
        let power: [EchoPowerSample] = [
            .init(date: start + 5, machine: .bike, watts: 200, segment: 0, position: .init(block: 0, set: 0)),
            .init(date: start + 8, machine: .bike, watts: 100, segment: 0, position: .init(block: 0, set: 0)),
            .init(date: start + 35, machine: .bike, watts: 900, segment: 1),
            .init(date: start + 45, machine: .rower, watts: 90, segment: 2),
            .init(date: start + 55, machine: .bike, watts: 900, segment: 3),
        ]
        let workout = CompletedWorkout(title: plan.title, summary: try XCTUnwrap(engine.summary), log: engine.log,
                                       indoorBikeSummary: .init(distanceMeters: 300),
                                       rogueMachineSummaries: [.rower: .init(distanceMeters: 75)],
                                       echoTrace: EchoWorkoutTrace(power: power, heartRate: [.init(date: start + 4, bpm: 100)]),
                                       pauses: engine.completedPauses, maxHeartRate: 190)
        let stats = CardioExerciseHistory.summarize(workout: workout, healthSamples: [
            .init(date: start + 4, bpm: 150), .init(date: start + 15, bpm: 230),
            .init(date: start + 43, bpm: 120), .init(date: start + 53, bpm: 120)
        ], maxHeartRate: 220)
        let bike = try XCTUnwrap(stats["echo-airbike"])
        XCTAssertEqual(try XCTUnwrap(bike.score), 50 / 0.3, accuracy: 0.001)
        XCTAssertTrue(bike.scoreIsEstimate)
        XCTAssertTrue(bike.scoreSamples.isEmpty)
        XCTAssertEqual(bike.distanceMeters, 300)
        XCTAssertEqual(bike.powerSamples.map(\.watts), [200, 100, 900])
        XCTAssertEqual(bike.heartRateByInterval.flatMap { $0 }.map(\.bpm), [100])
        XCTAssertEqual(bike.activeSeconds, 30)
        XCTAssertEqual(bike.averageWatts, 400)
        XCTAssertEqual(bike.peakWatts, 900)
        XCTAssertEqual(bike.heartRate?.average, 100)
        XCTAssertEqual(bike.heartRate?.max, 100)
        XCTAssertNil(bike.zoneTwoSeconds)
        let rower = try XCTUnwrap(stats["echo-rower"])
        XCTAssertEqual(rower.score, 800)
        XCTAssertEqual(rower.averageWatts, 90)
        XCTAssertEqual(rower.zoneTwoSeconds, 10)
        XCTAssertEqual(rower.distanceMeters, 75)
        XCTAssertEqual(rower.zoneSeconds[2], 10)
    }

    func testCardioExerciseHistoryAddsRepeatedWorkIntervalsWithoutCountingRest() throws {
        let start = Date(timeIntervalSince1970: 100)
        let plan = WorkoutPlan(title: "Cardio", blocks: [
            .straightSets("easy-run", count: 2, target: .duration(seconds: 20), recovery: .rest(10))
        ])
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        engine.tick(now: start + 20)
        engine.tick(now: start + 30)
        engine.tick(now: start + 50)
        let workout = CompletedWorkout(kind: .cardio, title: plan.title, summary: try XCTUnwrap(engine.summary), log: engine.log)
        let stats = CardioExerciseHistory.summarize(workout: workout, healthSamples: [
            .init(date: start + 5, bpm: 130), .init(date: start + 15, bpm: 130), .init(date: start + 25, bpm: 195),
            .init(date: start + 32, bpm: 125), .init(date: start + 42, bpm: 150)
        ], maxHeartRate: 200)
        let run = try XCTUnwrap(stats["easy-run"])
        XCTAssertEqual(run.activeSeconds, 40)
        XCTAssertEqual(run.heartRate?.average, 133.75)
        XCTAssertEqual(run.heartRate?.max, 150)
        XCTAssertEqual(run.zoneTwoSeconds, 20)
        XCTAssertNil(run.averageWatts)
        XCTAssertNil(run.peakWatts)
        XCTAssertNil(run.score)
    }

    func testCardioScoreUsesNearbyLaterHeartRateAndPreservesTrueGaps() throws {
        let start = Date(timeIntervalSince1970: 100)
        let plan = WorkoutPlan(title: "Ride", blocks: [
            PlannedBlock("echo-airbike", sets: [PlannedSet(.duration(seconds: 45))])
        ])
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        engine.tick(now: start + 45)
        let times: [TimeInterval] = [0, 5, 8, 11, 15, 22, 26, 30, 35, 36, 40]
        let distance = zip(times, times.dropFirst()).map { from, to in
            CardioDistanceInterval(start: start + from, end: start + to, meters: (to - from) * 5,
                                   position: .init(block: 0, set: 0), heartRate: nil)
        }
        let workout = CompletedWorkout(kind: .cardio, title: plan.title, summary: try XCTUnwrap(engine.summary),
                                       log: engine.log, cardioDistance: distance)
        let stats = CardioExerciseHistory.summarize(workout: workout, healthSamples: [
            .init(date: start, bpm: 100), .init(date: start + 12, bpm: 100),
            .init(date: start + 21, bpm: 120), .init(date: start + 40, bpm: 120)
        ], maxHeartRate: nil)
        let ride = try XCTUnwrap(stats["echo-airbike"])
        XCTAssertEqual(ride.scoreSamples.map { $0.date.timeIntervalSince(start) }, [5, 8, 11, 15, 22, 26, 30, 36, 40])
        XCTAssertEqual(ride.scoreSamples.map(\.segment), [0, 0, 0, 0, 0, 0, 0, 1, 1])
        XCTAssertEqual(try XCTUnwrap(ride.scoreSamples.first?.beatsPerKilometer), 1000.0 / 3, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(ride.score), (15 * (1000.0 / 3) + 20 * 400) / 35, accuracy: 0.001)
        XCTAssertFalse(ride.scoreIsEstimate)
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

    func testRememberedMonitorIsScopedToTheProfileAndMachine() throws {
        let suite = "FitnessMachineDataTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profileID = UUID()
        let device = BluetoothFitnessMachine.Device(id: UUID(), name: "Echo Bike")
        let pairing = RogueEchoPairing(profileID: profileID, locationID: "gym", machine: .bike)
        pairing.save(device, in: defaults)
        XCTAssertEqual(pairing.device(in: defaults)?.id, device.id)
        // The last monitor this person connected for the bike is found at their other locations too.
        XCTAssertEqual(RogueEchoPairing(profileID: profileID, locationID: "home", machine: .bike).device(in: defaults)?.id, device.id)
        XCTAssertNil(RogueEchoPairing(profileID: profileID, locationID: "gym", machine: .rower).device(in: defaults))
        XCTAssertNil(RogueEchoPairing(profileID: UUID(), locationID: "gym", machine: .bike).device(in: defaults))
        pairing.forget(in: defaults)
        XCTAssertNil(pairing.device(in: defaults))
    }
}
