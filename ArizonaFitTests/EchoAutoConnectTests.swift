import XCTest
@testable import ArizonaFit

final class EchoAutoConnectTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""
    private let dan = UUID()
    private let partner = UUID()

    override func setUpWithError() throws {
        suite = "EchoAutoConnectTests.\(UUID())"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func device(_ name: String) -> BluetoothFitnessMachine.Device { .init(id: UUID(), name: name) }

    func testLastMonitorIsUsedWhereNoneWasPicked() {
        let bike = device("Echo Bike")
        RogueEchoPairing(profileID: dan, locationID: "garage", machine: .bike).save(bike, in: defaults)
        XCTAssertEqual(RogueEchoPairing(profileID: dan, locationID: "gym", machine: .bike).device(in: defaults)?.id, bike.id)
        // Not for another machine, and not for someone else in the household.
        XCTAssertNil(RogueEchoPairing(profileID: dan, locationID: "gym", machine: .rower).device(in: defaults))
        XCTAssertNil(RogueEchoPairing(profileID: partner, locationID: "garage", machine: .bike).device(in: defaults))
    }

    func testTheMonitorPickedForALocationWinsThere() {
        let garageBike = device("Garage bike"), gymBike = device("Gym bike")
        RogueEchoPairing(profileID: dan, locationID: "garage", machine: .bike).save(garageBike, in: defaults)
        RogueEchoPairing(profileID: dan, locationID: "gym", machine: .bike).save(gymBike, in: defaults)
        XCTAssertEqual(RogueEchoPairing(profileID: dan, locationID: "garage", machine: .bike).device(in: defaults)?.id, garageBike.id)
        XCTAssertEqual(RogueEchoPairing(profileID: dan, locationID: "gym", machine: .bike).device(in: defaults)?.id, gymBike.id)
        // Somewhere new gets the last one connected.
        XCTAssertEqual(RogueEchoPairing(profileID: dan, locationID: "travel", machine: .bike).device(in: defaults)?.id, gymBike.id)
    }

    func testMonitorsSavedBeforeThisUpdateAreFoundOnlyWhenThereIsOne() {
        // Saved by the earlier version: only the location key, no last monitor.
        let rower = device("Echo Rower")
        defaults.set([rower.id.uuidString, rower.name], forKey: "rogueEcho.\(dan).garage.rower")
        XCTAssertEqual(RogueEchoPairing(profileID: dan, locationID: "gym", machine: .rower).device(in: defaults)?.id, rower.id)
        // Two different rowers saved at two places: no guessing between them.
        let other = device("Gym rower")
        defaults.set([other.id.uuidString, other.name], forKey: "rogueEcho.\(dan).gym2.rower")
        XCTAssertNil(RogueEchoPairing(profileID: dan, locationID: "travel", machine: .rower).device(in: defaults))
        XCTAssertEqual(RogueEchoPairing(profileID: dan, locationID: "garage", machine: .rower).device(in: defaults)?.id, rower.id)
    }

    func testForgetMonitorForgetsItEverywhere() {
        let ski = device("Echo Ski")
        let garage = RogueEchoPairing(profileID: dan, locationID: "garage", machine: .ski)
        let gym = RogueEchoPairing(profileID: dan, locationID: "gym", machine: .ski)
        garage.save(ski, in: defaults)
        gym.save(ski, in: defaults)
        gym.forget(in: defaults)
        XCTAssertNil(gym.device(in: defaults))
        XCTAssertNil(garage.device(in: defaults))
        XCTAssertNil(RogueEchoPairing(profileID: dan, locationID: "travel", machine: .ski).device(in: defaults))
    }

    func testForgettingOneMonitorKeepsAnother() {
        let old = device("Old bike"), new = device("New bike")
        let garage = RogueEchoPairing(profileID: dan, locationID: "garage", machine: .bike)
        let gym = RogueEchoPairing(profileID: dan, locationID: "gym", machine: .bike)
        garage.save(old, in: defaults)
        gym.save(new, in: defaults)
        garage.forget(in: defaults)
        XCTAssertEqual(gym.device(in: defaults)?.id, new.id)
        // With the garage's own monitor gone, the garage falls back to the last one connected.
        XCTAssertEqual(garage.device(in: defaults)?.id, new.id)
    }

    func testMonitorsSavedUnderEarlierIDsMoveToThePersonWhoKeepsOne() {
        let bike = device("Echo Bike"), rower = device("Echo Rower")
        let earlier = (0..<9).map { _ in UUID() }
        for id in earlier { defaults.set([bike.id.uuidString, bike.name], forKey: "rogueEcho.\(id).home.bike") }
        defaults.set([rower.id.uuidString, rower.name], forKey: "rogueEcho.\(earlier[3]).home.rower")
        RogueEchoPairing.adoptEarlierMonitors(for: dan, in: defaults)
        XCTAssertEqual(RogueEchoPairing(profileID: dan, locationID: "home", machine: .bike).device(in: defaults)?.id, bike.id)
        XCTAssertEqual(RogueEchoPairing(profileID: dan, locationID: "gym", machine: .rower).device(in: defaults)?.id, rower.id)
        for id in earlier { XCTAssertNil(RogueEchoPairing(profileID: id, locationID: "home", machine: .bike).device(in: defaults)) }
    }

    func testEarlierMonitorsAreNotGuessedBetweenOrPutOverANewOne() {
        let one = device("One"), two = device("Two"), kept = device("Kept")
        defaults.set([one.id.uuidString, one.name], forKey: "rogueEcho.\(UUID()).home.bike")
        defaults.set([two.id.uuidString, two.name], forKey: "rogueEcho.\(UUID()).home.bike")
        defaults.set([one.id.uuidString, one.name], forKey: "rogueEcho.\(UUID()).home.ski")
        let ski = RogueEchoPairing(profileID: dan, locationID: "home", machine: .ski)
        ski.save(kept, in: defaults)
        RogueEchoPairing.adoptEarlierMonitors(for: dan, in: defaults)
        XCTAssertNil(RogueEchoPairing(profileID: dan, locationID: "home", machine: .bike).device(in: defaults))
        XCTAssertEqual(ski.device(in: defaults)?.id, kept.id)
    }

    @MainActor
    func testStopTryingEndsAnAutomaticTryButNotAScanByHand() {
        let pairing = RogueEchoPairing(profileID: UUID(), locationID: "home", machine: .bike)
        pairing.save(device("Asleep"))
        defer { pairing.forget() }
        let bike = BluetoothFitnessMachine()
        bike.reconnect(pairing)
        XCTAssertEqual(bike.state, .scanning)
        bike.stopTrying()
        XCTAssertEqual(bike.state, .idle)
        bike.scan(for: .bike)
        bike.stopTrying()
        XCTAssertEqual(bike.state, .scanning)
        bike.disconnect()
    }

    func testRetriesAreQuickAtFirstThenSteady() {
        XCTAssertEqual((0..<5).map { BluetoothFitnessMachine.retryDelay(afterAttempt: $0) }, [3, 3, 3, 3, 3])
        XCTAssertEqual(BluetoothFitnessMachine.retryDelay(afterAttempt: 5), 10)
        XCTAssertEqual(BluetoothFitnessMachine.retryDelay(afterAttempt: 40), 10)
    }
}
