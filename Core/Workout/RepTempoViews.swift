import AVFoundation
import SwiftUI

struct RepTempoControls: View {
    let position: WorkoutPosition
    var targetReps: Int? = nil
    var canStart = true
    var isCompact = false
    @Binding var tempo: RepTempo?
    let playCue: (RepTempo.Phase) -> Void

    var body: some View {
        if let tempo, tempo.position == position {
            RepTempoDisplay(tempo: tempo, isCompact: isCompact, stop: { self.tempo = nil }, restart: canStart ? start : nil, playCue: playCue)
        } else {
            Button(action: start) { Label("Start pacing", systemImage: "metronome") }
                .buttonStyle(.bordered)
                .disabled(!canStart)
        }
    }

    private func start() {
        guard canStart else { return }
        tempo = RepTempo.start(position: position, targetReps: targetReps, at: Date())
    }
}

struct RepTempoDisplay: View {
    let tempo: RepTempo
    /// The phase and the button share a line, for where height is short.
    var isCompact = false
    var stop: (() -> Void)? = nil
    var restart: (() -> Void)? = nil
    var playCue: ((RepTempo.Phase) -> Void)? = nil
    @Environment(\.scenePhase) private var scenePhase

    private var cuesEnabled: Bool {
        playCue != nil && tempo.settings.cues && !tempo.isPaused && scenePhase != .background
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let frame = tempo.frame(at: context.date)
            if frame.phase == .finished {
                if let restart {
                    Button(action: restart) { Label("Start pacing", systemImage: "metronome") }
                        .buttonStyle(.bordered)
                }
            } else {
                let isMoving = frame.phase == .lift || frame.phase == .lower
                VStack(spacing: isCompact ? 3 : 6) {
                    if isCompact {
                        HStack(spacing: 16) {
                            if isMoving { phaseName(frame.phase) }
                            stopButton
                        }
                        if isMoving { ProgressView(value: frame.progress).accessibilityHidden(true) }
                    } else {
                        if isMoving {
                            phaseName(frame.phase)
                            ProgressView(value: frame.progress).accessibilityHidden(true)
                        }
                        stopButton
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: cuesEnabled ? tempo : nil) { if cuesEnabled { await cueBoundaries() } }
    }

    private func phaseName(_ phase: RepTempo.Phase) -> some View {
        Text(phase == .lift ? "Lift" : "Drop").font(.title2.bold())
    }

    @ViewBuilder
    private var stopButton: some View {
        if let stop {
            Button("Stop pacing", systemImage: "stop.fill", action: stop)
                .buttonStyle(.bordered)
        }
    }

    private func cueBoundaries() async {
        guard let playCue, tempo.settings.cues else { return }
        let voice = AVSpeechSynthesisVoice(language: Bundle.main.preferredLocalizations.first ?? "en")
            ?? AVSpeechSynthesisVoice(language: nil)
        let speech = AVSpeechSynthesizer()
        speech.usesApplicationAudioSession = false
        defer { speech.stopSpeaking(at: .immediate) }
        while let boundary = tempo.frame(at: Date()).nextBoundary {
            do {
                try await Task.sleep(for: .seconds(max(0, boundary.timeIntervalSinceNow)))
            } catch { return }
            let now = Date()
            guard !Task.isCancelled, cuesEnabled else { return }
            let phase = tempo.frame(at: now).phase
            guard now.timeIntervalSince(boundary) < 0.25, phase == .lift || phase == .lower else { continue }
            guard let voice else {
                playCue(phase)
                continue
            }
            // A late prompt should never queue behind the next movement.
            if speech.isSpeaking { speech.stopSpeaking(at: .immediate) }
            let utterance = AVSpeechUtterance(string: phase == .lift ? String(localized: "Lift") : String(localized: "Drop"))
            utterance.voice = voice
            speech.speak(utterance)
        }
    }
}
