import Foundation
import AVFoundation

/// Speaks each exercise and target, rests, countdowns, water breaks and the finish. Music gets quieter while it speaks. On or off in Settings and in the workout.
@MainActor
final class SpokenCoach: NSObject, ObservableObject {
    static let enabledKey = "spokenCoachEnabled"
    static let detailKey = "spokenCoachDetail"
    static let countdownKey = "spokenCoachCountdown"
    static let ducksMusicKey = "spokenCoachDucksMusic"
    static let hapticsKey = "workoutCueHaptics"

    private let synthesizer = AVSpeechSynthesizer()
    private var tracker = CoachTracker()
    private var isInterrupted = false
    @Published private(set) var playbackUnavailable = false
    private var interruptionObserver: NSObjectProtocol?
    private let library: ExerciseLibrary

    init(library: ExerciseLibrary = .bundled) {
        self.library = library
        super.init()
        synthesizer.delegate = self
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            Task { @MainActor [weak self] in self?.handleInterruption(type) }
        }
    }

    deinit {
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
    }

    /// Call on every workout tick; says whatever is new.
    func update(engine: WorkoutEngine, now: Date, units: UnitSystem) {
        guard !isInterrupted else { return }
        for cue in tracker.cues(engine: engine, now: now) {
            say(cue, units: units)
        }
    }

    /// Says one cue now (for example a water break).
    func say(_ cue: CoachCue, units: UnitSystem) {
        let defaults = UserDefaults.standard
        let detail = defaults.string(forKey: Self.detailKey).flatMap(CoachDetail.init(rawValue:)) ?? .standard
        let countdown = defaults.string(forKey: Self.countdownKey).flatMap(CoachCountdown.init(rawValue:)) ?? .tenAndFinal
        guard !isInterrupted, detail.includes(cue) else { return }
        if case .countdown(let seconds) = cue, !countdown.includes(seconds) { return }
        let text = CoachSpeech.text(for: cue, library: library, units: units, detail: detail)
        guard !text.isEmpty else { return }
        // A countdown shouldn't wait behind a long sentence.
        if case .countdown = cue, synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .word) }
        speak(text)
    }

    private func handleInterruption(_ type: AVAudioSession.InterruptionType) {
        if type == .began {
            isInterrupted = true
            synthesizer.stopSpeaking(at: .immediate)
        } else {
            resumePlayback()
        }
    }

    /// An interruption can leave the app inactive without sending an end notification.
    func resumePlayback() {
        guard isInterrupted || playbackUnavailable else { return }
        isInterrupted = false
        playbackUnavailable = false
        tracker = CoachTracker()
    }

    /// Stops talking and forgets what was said (turned off, or the workout closed).
    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        tracker = CoachTracker()
        playbackUnavailable = false
        deactivateAudio()
    }

    private func speak(_ text: String) {
        let active = activateAudio()
        playbackUnavailable = !active
        guard active else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: CoachSpeech.voiceLanguage)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    private func activateAudio() -> Bool {
        let session = AVAudioSession.sharedInstance()
        let ducks = UserDefaults.standard.object(forKey: Self.ducksMusicKey) as? Bool ?? true
        let options: AVAudioSession.CategoryOptions = ducks ? [.duckOthers, .interruptSpokenAudioAndMixWithOthers] : [.mixWithOthers]
        do {
            try session.setCategory(.playback, mode: .voicePrompt, options: options)
            try session.setActive(true)
            return true
        } catch {
            DiagnosticLog.shared.record("spoken coach: audio session: \(error.localizedDescription)")
            return false
        }
    }

    private func deactivateAudio() {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    fileprivate func finishedSpeaking() {
        deactivateAudio()
    }
}

extension SpokenCoach: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finishedSpeaking() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finishedSpeaking() }
    }
}

/// The words for each cue, in the app's language (English or Spanish).
enum CoachSpeech {
    /// The language the app runs in, so the voice matches the screen.
    static var languageCode: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    /// A voice for that language: the device's own accent when it matches, else US English or Mexican Spanish.
    static var voiceLanguage: String {
        let device = AVSpeechSynthesisVoice.currentLanguageCode()
        if device.hasPrefix(languageCode) { return device }
        return languageCode == "es" ? "es-MX" : "en-US"
    }

    static func text(for cue: CoachCue, library: ExerciseLibrary, units: UnitSystem, detail: CoachDetail) -> String {
        switch cue {
        case .startSet(let exerciseID, let set, let count, let target, let weight):
            let name = library.exercise(id: exerciseID)?.name ?? exerciseID
            if detail == .minimal { return name + "." }
            var parts = [name + "."]
            if count > 1 { parts.append(String(localized: "Set \(set) of \(count).")) }
            parts.append(targetText(target, weight: weight, units: units))
            if detail == .detailed, set == 1, let tip = library.exercise(id: exerciseID)?.cues.first {
                parts.append(tip + ".")
            }
            return parts.joined(separator: " ")
        case .rest(let seconds, let kind, let nextID):
            let next = library.exercise(id: nextID)?.name ?? nextID
            let length = duration(seconds)
            if detail == .minimal {
                return kind == .walk ? String(localized: "Walk for \(length).") : String(localized: "Rest \(length).")
            }
            return kind == .walk
                ? String(localized: "Walk for \(length). Next: \(next).")
                : String(localized: "Rest \(length). Next: \(next).")
        case .countdown(let seconds):
            return seconds == 10 ? String(localized: "10 seconds.") : "\(seconds)"
        case .station(let label):
            return String(localized: String.LocalizationValue(label)) + "."
        case .halfway:
            return String(localized: "Halfway.")
        case .water:
            return String(localized: "Water break. Take a few sips.")
        case .zone(.easeOff):
            return String(localized: "Above your target zone. Ease off a little.")
        case .zone(.pickUp):
            return String(localized: "Below your target zone. Pick it up a little.")
        case .zone(.backInZone):
            return String(localized: "Back in your target zone.")
        case .finished(let minutes, let sets):
            return String(localized: "Workout complete. \(duration(minutes * 60)), \(sets) sets. Nice work.")
        }
    }

    private static func targetText(_ target: SetTarget, weight: Double?, units: UnitSystem) -> String {
        switch target {
        case .reps(let reps):
            if let weight, weight > 0 {
                return String(localized: "\(reps) reps at \(mass(weight, units: units)).")
            }
            return String(localized: "\(reps) reps.")
        case .duration(let seconds):
            return duration(seconds) + "."
        case .maxReps:
            return String(localized: "As many good reps as you can.")
        case .maxDuration:
            return String(localized: "Hold as long as you can.")
        case .repsInTime(let seconds):
            return String(localized: "As many reps as you can in \(duration(seconds)).")
        }
    }

    /// "1 minute, 30 seconds" in the app's language.
    static func duration(_ seconds: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : (seconds >= 60 ? [.minute, .second] : [.second])
        formatter.zeroFormattingBehavior = .dropAll
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: languageCode)
        formatter.calendar = calendar
        return formatter.string(from: TimeInterval(max(seconds, 0))) ?? "\(seconds)"
    }

    /// "25 pounds" / "12.5 kilograms".
    private static func mass(_ value: Double, units: UnitSystem) -> String {
        let measurement = Measurement(value: value, unit: units == .imperial ? UnitMass.pounds : UnitMass.kilograms)
        return measurement.formatted(.measurement(width: .wide, usage: .asProvided)
            .locale(Locale(identifier: languageCode)))
    }
}
