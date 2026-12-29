import Foundation

/// A pacing aid. Its cue count is independent of the workout's logged reps.
struct RepTempo: Codable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable { case phases, beat }
    enum Phase: String, Sendable { case ready, lower, hold, lift, beat, finished }

    struct Settings: Codable, Equatable, Sendable {
        var mode: Mode = .phases
        var lowerSeconds = 3
        var holdSeconds = 1
        var liftSeconds = 1
        var liftFirst = false
        var repsPerMinute = 30
        var cues = false

        static let liftDrop = Self(holdSeconds: 0, liftFirst: true, cues: true)

        var phases: [(phase: Phase, duration: Double)] {
            if mode == .beat { return [(.beat, 60 / Double(min(120, max(20, repsPerMinute))))] }
            let lower = (Phase.lower, Double(min(8, max(1, lowerSeconds))))
            let lift = (Phase.lift, Double(min(8, max(1, liftSeconds))))
            var phases = [liftFirst ? lift : lower]
            if holdSeconds > 0 { phases.append((.hold, Double(min(8, holdSeconds)))) }
            phases.append(liftFirst ? lower : lift)
            return phases
        }
    }

    struct Frame {
        let phase: Phase
        let cue: Int?
        let progress: Double
        let remaining: TimeInterval
        let nextBoundary: Date?
    }

    static let leadIn: TimeInterval = 3
    let position: WorkoutPosition
    let settings: Settings
    let targetReps: Int?
    private(set) var startsAt: Date
    private(set) var manuallyPaused = false
    private(set) var workoutPaused = false
    private var pausedAt: Date?

    var isPaused: Bool { pausedAt != nil }

    init(position: WorkoutPosition, settings: Settings, targetReps: Int?, now: Date, leadInSeconds: TimeInterval = RepTempo.leadIn) {
        self.position = position
        self.settings = settings
        self.targetReps = targetReps.flatMap { $0 > 0 ? $0 : nil }
        startsAt = now + leadInSeconds
    }

    static func start(position: WorkoutPosition, targetReps: Int? = nil, at now: Date) -> Self {
        // Give the view time to attach the audio task before the first lift cue.
        Self(position: position, settings: .liftDrop, targetReps: targetReps, now: now, leadInSeconds: 0.5)
    }

    mutating func setPaused(manually: Bool? = nil, workout: Bool? = nil, at now: Date) {
        if let manually { manuallyPaused = manually }
        if let workout { workoutPaused = workout }
        if manuallyPaused || workoutPaused {
            if pausedAt == nil { pausedAt = now }
        } else if let pausedAt {
            startsAt += max(0, now.timeIntervalSince(pausedAt))
            self.pausedAt = nil
        }
    }

    func frame(at now: Date) -> Frame {
        let elapsed = (pausedAt ?? now).timeIntervalSince(startsAt)
        if elapsed < 0 {
            return Frame(phase: .ready, cue: nil, progress: max(0, 1 + elapsed / Self.leadIn),
                         remaining: -elapsed, nextBoundary: isPaused ? nil : startsAt)
        }
        let phases = settings.phases
        let cycle = phases.reduce(0) { $0 + $1.duration }
        // Allow for rounding when a fractional beat is represented as a Date.
        let cycleIndex = Int((elapsed + 0.000_001) / cycle)
        if let targetReps, cycleIndex >= targetReps {
            return Frame(phase: .finished, cue: nil, progress: 1, remaining: 0, nextBoundary: nil)
        }
        var phaseStart = Double(cycleIndex) * cycle
        for (phase, duration) in phases {
            let end = phaseStart + duration
            if elapsed + 0.000_001 < end {
                return Frame(phase: phase, cue: cycleIndex + 1, progress: max(0, (elapsed - phaseStart) / duration),
                             remaining: end - elapsed, nextBoundary: isPaused ? nil : startsAt + end)
            }
            phaseStart = end
        }
        return Frame(phase: .finished, cue: nil, progress: 1, remaining: 0, nextBoundary: nil)
    }
}
