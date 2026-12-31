import SwiftUI
import UIKit

/// What changes on every frame. Only the scene and the live numbers observe it.
@MainActor
final class GameFrame: ObservableObject {
    @Published fileprivate(set) var game: any PowerGame
    @Published fileprivate(set) var watts = 0.0

    init(game: any PowerGame) { self.game = game }
}

/// Runs one game: reads the monitor, steps the rules with the display, and keeps the workout behind it.
@MainActor
final class GameRunner: ObservableObject {
    enum Phase: Equatable {
        /// Waiting for the monitor, then for the first pull or pedal stroke.
        case ready
        case countdown(Int)
        case playing
        case paused
        case finished
    }

    static let countdownSeconds = 3
    /// Effort that counts as moving.
    static let startWatts = 15.0

    private(set) var configuration: GameConfiguration
    let monitor = BluetoothFitnessMachine()
    let frame: GameFrame
    @Published private(set) var phase = Phase.ready
    /// The workout behind the game: one continuous set on the machine.
    private(set) var workoutID = UUID()
    private(set) var engine: WorkoutEngine
    private(set) var peakWatts = 0.0
    private(set) var averageWatts = 0.0
    var haptics = true

    #if DEBUG
    /// Development builds can play without a machine. Those games aren't saved.
    @Published var practiceWatts: Double?
    #endif

    private var filter = PowerFilter()
    private var recorder = FitnessMachineRecorder()
    private var power = EchoPowerRecorder()
    private var recordedReading: Date?
    private var link: DisplayLink?
    private var countdownLeft = 0.0

    init(configuration: GameConfiguration, ghost: GhostRide?) {
        self.configuration = configuration
        frame = GameFrame(game: Self.makeGame(configuration, ghost: ghost))
        engine = Self.makeEngine(configuration)
    }

    private static func makeGame(_ configuration: GameConfiguration, ghost: GhostRide?) -> any PowerGame {
        let game = GameFactory.make(configuration)
        guard var climb = game as? HillClimbGame else { return game }
        climb.ghost = ghost
        return climb
    }

    private static func makeEngine(_ configuration: GameConfiguration) -> WorkoutEngine {
        WorkoutEngine(plan: WorkoutPlan(title: configuration.title, blocks: [
            PlannedBlock(configuration.machine.exerciseID, sets: [PlannedSet(.maxDuration)]),
        ]))
    }

    var isPractice: Bool {
        #if DEBUG
        practiceWatts != nil
        #else
        false
        #endif
    }

    var isReceiving: Bool { isPractice || (monitor.state == .connected && monitor.machine == configuration.machine) }

    // MARK: Commands

    func open(_ pairing: RogueEchoPairing) {
        if link == nil { link = DisplayLink { [weak self] seconds in self?.tick(seconds) } }
        monitor.reconnect(pairing)
    }

    func close() {
        link?.stop()
        link = nil
        monitor.disconnect()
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
        recorder.breakContinuity()
        power.breakContinuity()
    }

    /// Counts down again, so the fan is moving before the game does.
    func resume() {
        guard phase == .paused, isReceiving else { return }
        beginCountdown()
    }

    /// Ends the game now and keeps the score so far.
    func end() {
        guard engine.startedAt != nil, phase != .finished else { return }
        finish()
    }

    /// A hill climb rides the same course against the latest ghost, and an expedition level is always the same. Every other game gets a new course.
    func playAgain(ghost: GhostRide?) {
        if configuration.kind != .hillClimb { configuration.seed = .random(in: .min ... .max) }
        frame.game = Self.makeGame(configuration, ghost: ghost)
        engine = Self.makeEngine(configuration)
        workoutID = UUID()
        recorder = FitnessMachineRecorder()
        power = EchoPowerRecorder()
        peakWatts = 0
        averageWatts = 0
        phase = .ready
    }

    /// Moves on to the expedition's next level, which is on another machine. Open that machine's monitor next.
    func playNextLevel(steadyWatts: Int) {
        guard let level = nextLevel else { return }
        if level.machine != configuration.machine { monitor.disconnect() }
        configuration.level = level.number
        configuration.steadyWatts = steadyWatts
        playAgain(ghost: nil)
    }

    /// The level after the one just finished.
    var nextLevel: ExpeditionLevel? {
        guard let trip = frame.game as? ExpeditionGame, trip.result != nil else { return nil }
        return ExpeditionLevel.all.first { $0.number == trip.level.number + 1 }?.on(trip.level.difficulty)
    }

    // MARK: Every frame

    private func tick(_ seconds: TimeInterval) {
        let now = Date()
        readMonitor(now)
        let reading = monitor.reading
        #if DEBUG
        let latest = practiceWatts ?? reading?.metrics.powerWatts.map(Double.init)
        let age = practiceWatts == nil ? reading.map { now.timeIntervalSince($0.date) } ?? .infinity : 0
        #else
        let latest = reading?.metrics.powerWatts.map(Double.init)
        let age = reading.map { now.timeIntervalSince($0.date) } ?? .infinity
        #endif
        filter.step(min(seconds, 0.25), latest: latest, age: age)
        if frame.watts != filter.watts { frame.watts = filter.watts }

        switch phase {
        case .ready:
            if isReceiving, filter.watts >= Self.startWatts { beginCountdown() }
        case .countdown(let shown):
            guard isReceiving else {
                phase = engine.startedAt == nil ? .ready : .paused
                return
            }
            countdownLeft -= seconds
            if countdownLeft <= 0 {
                if engine.startedAt == nil { engine.start(at: now) } else { engine.resume(at: now) }
                phase = .playing
                tap(.medium)
            } else if Int(countdownLeft.rounded(.up)) != shown {
                phase = .countdown(Int(countdownLeft.rounded(.up)))
                tap(.light)
            }
        case .playing:
            guard isReceiving else { return pause() }
            play(seconds, strokeRate: reading?.metrics.strokesPerMinute)
        case .paused, .finished:
            break
        }
    }

    private func play(_ seconds: TimeInterval, strokeRate: Double?) {
        var game = frame.game
        let before = game.elapsed
        game.advance(seconds, input: GameInput(watts: filter.watts, strokeRate: strokeRate))
        let events = game.takeEvents()
        if game.elapsed > 0 { averageWatts += (filter.watts - averageWatts) * (game.elapsed - before) / game.elapsed }
        peakWatts = max(peakWatts, filter.watts)
        frame.game = game
        for event in events { feel(event) }
        if game.isOver { finish() }
    }

    private func beginCountdown() {
        countdownLeft = Double(Self.countdownSeconds)
        phase = .countdown(Self.countdownSeconds)
        tap(.light)
    }

    private func finish() {
        let now = Date()
        // A game ended from the pause screen stopped when it was paused.
        let end = engine.pausedAt ?? now
        engine.resume(at: end)
        engine.completeSet(SetResult(), at: end)
        if let summary = recorder.summary {
            if configuration.machine == .bike { engine.indoorBikeSummary = summary }
            else { engine.rogueMachineSummaries = [configuration.machine: summary] }
        }
        engine.echoPowerSamples = power.samples.isEmpty ? nil : power.samples
        phase = .finished
    }

    /// Records the machine's own numbers while the game runs, the same way a guided workout does.
    private func readMonitor(_ now: Date) {
        guard phase == .playing, !isPractice, let reading = monitor.reading, reading.date != recordedReading else { return }
        recordedReading = reading.date
        recorder.record(reading)
        if let watts = reading.metrics.powerWatts {
            power.record(watts: watts, machine: configuration.machine, position: WorkoutPosition(block: 0, set: 0), at: reading.date)
        }
    }

    // MARK: Haptics

    private func feel(_ event: GameEvent) {
        switch event {
        case .jumped, .collected: tap(.light)
        case .landed: tap(.medium)
        case .overtook, .escaped: notify(.success)
        case .warning, .dropped, .missed: notify(.warning)
        case .lostLife: notify(.error)
        case .finished: notify(.success)
        }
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

/// Calls back once per screen refresh with the seconds since the last one.
@MainActor
private final class DisplayLink: NSObject {
    private let action: (TimeInterval) -> Void
    private var link: CADisplayLink?
    private var last: CFTimeInterval?

    init(_ action: @escaping (TimeInterval) -> Void) {
        self.action = action
        super.init()
        // The link keeps this object alive until `stop()`.
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        defer { last = link.timestamp }
        if let last { action(link.timestamp - last) }
    }

    func stop() {
        link?.invalidate()
        link = nil
    }
}
