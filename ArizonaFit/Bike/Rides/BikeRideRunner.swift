import SwiftUI
import UIKit

/// What changes on every frame of a ride. Only the scene and the live numbers observe it.
@MainActor
final class RideFrame: ObservableObject {
    /// Something that just happened, shown for a few seconds.
    struct Note {
        let text: String
        let isUrgent: Bool
        let until: TimeInterval
    }

    @Published fileprivate(set) var ride: BikeRide
    @Published fileprivate(set) var watts = 0.0
    @Published fileprivate(set) var cadence = 0.0
    fileprivate(set) var note: Note?

    init(ride: BikeRide) { self.ride = ride }
}

/// Runs a ride: reads the trainer, moves you along the trail, gives the trainer the hill you're on,
/// and keeps the workout behind it.
@MainActor
final class BikeRideRunner: ObservableObject {
    enum Phase: Equatable {
        /// Waiting for the trainer, then for the first turn of the pedals.
        case ready
        case countdown(Int)
        case playing
        case paused
        case finished
    }

    /// Standing still for this long pauses the ride. Pedaling goes on with it.
    static let restAfter: TimeInterval = 15

    let drive = BikeDrive()
    let frame: RideFrame
    @Published private(set) var phase = Phase.ready
    /// The workout behind the ride: one continuous set on the bike.
    private(set) var workoutID = UUID()
    private(set) var engine: WorkoutEngine
    private(set) var peakWatts = 0.0
    var heartRate: () -> Double? = { nil }
    var haptics = true { didSet { drive.haptics = haptics } }
    /// The pacer is drawn and counted. The frame's down button hides it.
    @Published private(set) var showsPacer = true
    /// The heart rates the auto shift keeps you in, when there's a max heart rate to work them out from.
    let shiftZone: HeartRateRange?
    /// Where the buttons on the screen steer: -1 is left, 1 is right.
    var touchSteer = 0.0

    #if DEBUG
    /// Development builds can ride without a trainer. Those rides aren't saved.
    @Published var practiceWatts: Double?
    #endif

    private var filter = PowerFilter()
    private var power = EchoPowerRecorder()
    private var link: DisplayLink?
    private var countdownLeft = 0.0
    private var still: TimeInterval = 0
    private var isResting = false
    private var sinceUpdate: TimeInterval = 0

    init(plan: RidePlan, zone: HeartRateRange?) {
        frame = RideFrame(ride: BikeRide(plan: plan, zone: zone))
        engine = .ride(title: plan.title)
        shiftZone = zone
        drive.shifters.onPress = { [weak self] in self?.press($0) }
    }

    // MARK: Buttons

    /// A button on the Zwift frame. The d-pad's left and right steer, and are read every frame instead.
    func press(_ button: RideButton) {
        switch button {
        case .left, .right: break
        case .a: sprint()
        case .b: lap()
        case .y: if phase == .playing { pause() } else { resume() }
        case .up: toggleAutoShift()
        case .down: togglePacer()
        }
    }

    func sprint() {
        guard phase == .playing else { return }
        frame.ride.sprint()
    }

    func lap() {
        guard phase == .playing else { return }
        frame.ride.lap()
    }

    /// Shifts for you to hold Zone 2, or stops doing that.
    func toggleAutoShift() {
        guard phase == .playing else { return }
        if drive.heldZone != nil {
            drive.hold(nil)
            note(String(localized: "Zone 2 auto shift off"), frame.ride)
        } else if let shiftZone {
            drive.hold(shiftZone)
            note(String(localized: "Zone 2 auto shift on"), frame.ride)
        } else {
            note(String(localized: "Auto shift needs your max heart rate"), isUrgent: true, frame.ride)
        }
    }

    /// One step across the trail, for anyone who can't hold a button down.
    func nudge(_ way: Double) {
        guard phase == .playing else { return }
        frame.ride.advance(0, input: RideInput(watts: 0), nudge: way * 0.3)
    }

    func togglePacer() {
        guard phase == .playing, frame.ride.pacer != nil else { return }
        showsPacer.toggle()
        note(showsPacer ? String(localized: "Pacer shown") : String(localized: "Pacer hidden"), frame.ride)
    }

    var isPractice: Bool {
        #if DEBUG
        practiceWatts != nil
        #else
        false
        #endif
    }

    private var isReceiving: Bool { isPractice || drive.trainer.state == .connected }

    // MARK: Commands

    /// Connects to the trainer and the handlebar used last.
    func open(profileID: UUID) {
        if link == nil { link = DisplayLink { [weak self] in self?.tick($0) } }
        drive.connect(profileID: profileID, riderKilograms: frame.ride.plan.riderKilograms)
    }

    func close() {
        link?.stop()
        link = nil
        drive.disconnect()
    }

    func pause() {
        switch phase {
        case .playing:
            engine.pause(at: Date())
            phase = .paused
        case .countdown:
            phase = engine.startedAt == nil ? .ready : .paused
        case .ready, .paused, .finished:
            break
        }
        isResting = false
        touchSteer = 0
        power.breakContinuity()
        drive.rest()
    }

    func resume() {
        guard phase == .paused, isReceiving else { return }
        beginCountdown()
    }

    /// Ends the ride here and keeps it as far as it got.
    func end() {
        guard engine.startedAt != nil, phase != .finished else { return }
        finish()
    }

    /// Back to the start, on the same trail or another one.
    func ride(_ plan: RidePlan) {
        frame.ride = BikeRide(plan: plan, zone: shiftZone)
        showsPacer = true
        frame.note = nil
        engine = .ride(title: plan.title)
        workoutID = UUID()
        power = EchoPowerRecorder()
        peakWatts = 0
        still = 0
        phase = .ready
    }

    // MARK: Every frame

    private func tick(_ seconds: TimeInterval) {
        let now = Date(), reading = drive.trainer.reading.current(at: now)
        var watts = reading.watts, cadence = reading.cadence
        #if DEBUG
        if let practiceWatts { (watts, cadence) = (practiceWatts, practiceWatts > 0 ? 80 : 0) }
        #endif
        filter.step(min(seconds, 0.25), latest: watts, age: 0)
        if frame.watts != filter.watts { frame.watts = filter.watts }
        if frame.cadence != cadence { frame.cadence = cadence }

        switch phase {
        case .ready:
            steer(seconds, road: 0)
            if isReceiving, filter.watts >= GameRunner.startWatts { beginCountdown() }
        case .countdown(let shown):
            steer(seconds, road: 0)
            guard isReceiving else {
                phase = engine.startedAt == nil ? .ready : .paused
                return
            }
            countdownLeft -= seconds
            if countdownLeft <= 0 {
                if engine.startedAt == nil { engine.start(at: now) } else { engine.resume(at: now) }
                still = 0
                phase = .playing
                tap(.medium)
            } else if Int(countdownLeft.rounded(.up)) != shown {
                phase = .countdown(Int(countdownLeft.rounded(.up)))
                tap(.light)
            }
        case .playing:
            guard isReceiving else { return pause() }
            play(seconds, cadence: cadence, now)
        case .paused:
            if isResting, isReceiving, filter.watts >= GameRunner.startWatts { beginCountdown() }
        case .finished:
            break
        }
    }

    private func play(_ seconds: TimeInterval, cadence: Double, _ now: Date) {
        var ride = frame.ride
        let turn = (drive.shifters.steer + touchSteer).clamped(to: -1...1)
        ride.advance(seconds, input: RideInput(watts: filter.watts, cadence: cadence, heartRate: heartRate(), steer: turn))
        let events = ride.takeEvents()
        peakWatts = max(peakWatts, filter.watts)
        for event in events { feel(event, ride) }
        if let note = frame.note, note.until <= ride.elapsed { frame.note = nil }
        frame.ride = ride
        steer(seconds, road: ride.trainerRoad)
        if !isPractice {
            power.record(watts: Int(filter.watts.rounded()), machine: .bike, position: WorkoutPosition(block: 0, set: 0), at: now)
        }
        still = filter.watts < 5 && ride.speed < 0.3 ? still + seconds : 0
        if ride.isOver {
            finish()
        } else if still > Self.restAfter {
            pause()
            isResting = true
        }
    }

    /// The trainer hears about the road ten times a second, which is more than it can follow.
    private func steer(_ seconds: TimeInterval, road: Double) {
        sinceUpdate += seconds
        guard sinceUpdate >= 0.1 else { return }
        drive.road = road
        drive.update(sinceUpdate)
        sinceUpdate = 0
    }

    private func beginCountdown() {
        isResting = false
        countdownLeft = Double(GameRunner.countdownSeconds)
        phase = .countdown(GameRunner.countdownSeconds)
        tap(.light)
    }

    private func finish() {
        engine = endedEngine ?? engine
        phase = .finished
        drive.rest()
    }

    /// The workout so far, as if the ride ended now. Nil before it starts.
    var endedEngine: WorkoutEngine? {
        engine.endingRide(frame.ride, peakWatts: peakWatts, power: power.samples, at: Date())
    }

    // MARK: Events

    private func feel(_ event: RideEvent, _ ride: BikeRide) {
        switch event {
        case .jumped: tap(.light)
        case .landed: tap(.medium)
        case .climbAhead: notify(.warning)
        case .climbStarted: tap(.heavy)
        case .climbHeld: note(String(localized: "Climb held!"), ride)
        case .climbMissed: note(String(localized: "Top of the climb"), ride)
        case .finished: notify(.success)
        case .forkAhead: tap(.light)
        case .forked(let isHigh): note(isHigh ? String(localized: "Over the hill") : String(localized: "The low line"), ride)
        case .hitRock:
            tap(.heavy)
            if haptics { drive.shifters.buzz() }
        case .sprint: note(String(localized: "Sprint!"), isUrgent: true, ride)
        case .sprintOver: tap(.light)
        case .lap(let lap):
            note(String(localized: "Lap \(lap.number): \(ActiveWorkoutView.clock(lap.seconds)), \(Int(lap.watts.rounded())) W"), ride)
        case .passedPacer: if showsPacer { note(String(localized: "You passed the pacer"), ride) }
        case .pacerPassed: if showsPacer { note(String(localized: "The pacer passed you"), isUrgent: true, ride) }
        case .zone(let nudge):
            switch nudge {
            case .easeOff: note(String(localized: "Ease off. The hills are getting easier too."), isUrgent: true, ride)
            case .pickUp: note(String(localized: "A little harder"), ride)
            case .backInZone: note(String(localized: "Back in Zone 2"), ride)
            }
        }
    }

    private func note(_ text: String, isUrgent: Bool = false, _ ride: BikeRide) {
        frame.note = .init(text: text, isUrgent: isUrgent, until: ride.elapsed + 5)
        notify(isUrgent ? .warning : .success)
    }

    private func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard haptics else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    private func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard haptics else { return }
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}
