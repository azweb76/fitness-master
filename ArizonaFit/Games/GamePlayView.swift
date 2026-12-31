import SwiftUI
import UIKit

/// A game, full screen: the scene, live numbers over it, and the start, pause and result panels.
struct GamePlayView: View {
    @ObservedObject var store: GameStore
    let onClose: () -> Void

    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SpokenCoach.hapticsKey) private var workoutHaptics = true
    @StateObject private var runner: GameRunner
    /// The monitor in use. An expedition moves to another machine on every level.
    @State private var pairing: RogueEchoPairing
    @State private var connecting = false
    @State private var isBest = false
    @State private var saved: WorkoutSaveResult?
    /// The workout behind the game just finished.
    @State private var workout: WorkoutCheckpoint?

    init(session: GameSession, pairing: RogueEchoPairing, store: GameStore, onClose: @escaping () -> Void) {
        self.store = store
        self.onClose = onClose
        _pairing = State(initialValue: pairing)
        _runner = StateObject(wrappedValue: GameRunner(configuration: session.configuration, ghost: session.ghost))
    }

    var body: some View {
        ZStack {
            GameCanvas(frame: runner.frame).ignoresSafeArea()
            VStack(spacing: 0) {
                GameHUD(frame: runner.frame, heartRate: training.allowsOwnerServices ? app.heartRate : nil,
                        isRunning: runner.phase == .playing || runner.phase == .finished)
                Spacer()
            }
            panel
            #if DEBUG
            if runner.phase == .playing {
                PracticeSlider(runner: runner).frame(maxHeight: .infinity, alignment: .bottom)
            }
            #endif
        }
        .overlay(alignment: .topTrailing) { cornerButton.padding(DesignTokens.spaceSM) }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $connecting) {
            FitnessMachineConnectionView(bike: runner.monitor, machine: pairing.machine, pairing: pairing)
        }
        .onAppear {
            runner.haptics = workoutHaptics
            runner.open(pairing)
            UIApplication.shared.isIdleTimerDisabled = true
            startHeartRate()
        }
        .onDisappear {
            runner.pause()
            keepOpenGame()
            runner.close()
            app.openGameID = nil
            // A game left unfinished counts as far as it got.
            Task { await app.saveInterruptedGames() }
            UIApplication.shared.isIdleTimerDisabled = false
            if app.activeWorkout == nil { app.heartRate.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: runner.open(pairing)
            case .inactive: runner.pause()
            case .background:
                runner.pause()
                keepOpenGame()
                runner.monitor.disconnect()
            @unknown default: break
            }
        }
        .onChange(of: runner.phase) { _, phase in
            switch phase {
            case .paused: keepOpenGame()
            case .finished: finish()
            case .ready, .countdown, .playing: break
            }
        }
        .task(id: runner.phase == .playing) {
            guard runner.phase == .playing else { return }
            while (try? await Task.sleep(for: .seconds(30))) != nil { keepOpenGame(inBackground: true) }
        }
    }

    // MARK: Panels

    @ViewBuilder
    private var cornerButton: some View {
        switch runner.phase {
        case .playing:
            CircleButton(title: "Pause", symbol: "pause.fill") { runner.pause() }
        case .ready:
            CircleButton(title: "Close", symbol: "xmark", action: onClose)
        case .countdown, .paused, .finished:
            EmptyView()
        }
    }

    @ViewBuilder
    private var panel: some View {
        switch runner.phase {
        case .ready:
            GameStartPanel(runner: runner, monitor: runner.monitor, connect: { connecting = true })
        case .countdown(let seconds):
            Text("\(seconds)")
                .font(.system(size: 150, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: seconds)
        case .playing:
            EmptyView()
        case .paused:
            GamePausePanel(runner: runner, monitor: runner.monitor, connect: { connecting = true })
        case .finished:
            GameResultPanel(runner: runner, isBest: isBest, best: store.book.best(for: runner.configuration), saved: saved,
                            retrySave: { if let workout { save(workout) } },
                            playAgain: { again { runner.playAgain(ghost: store.book.course(matching: runner.configuration)?.ghost) } },
                            playNext: playNextLevel, close: onClose)
        }
    }

    // MARK: Results

    private func again(_ start: () -> Void) {
        saved = nil
        workout = nil
        isBest = false
        start()
        startHeartRate()
    }

    private func playNextLevel() {
        guard let next = runner.nextLevel else { return }
        again { runner.playNextLevel(steadyWatts: store.book.steadyWatts(for: next.machine)) }
        pairing = .forGames(on: next.machine, profile: training.profile, memberID: pairing.profileID)
        runner.open(pairing)
    }

    private func startHeartRate() {
        guard training.allowsOwnerServices, app.activeWorkout == nil, !app.heartRate.isRunning else { return }
        // Heart rate starts in the same indoor mode as a HIIT class.
        app.heartRate.start(kind: .hiit)
    }

    private func finish() {
        guard !runner.isPractice else { return }
        isBest = store.record(runner.frame.game)
        let workout = app.gameWorkout(runner.engine, id: runner.workoutID)
        self.workout = workout
        if app.activeWorkout == nil { app.heartRate.stop() }
        if let workout { save(workout) }
    }

    private func save(_ workout: WorkoutCheckpoint) {
        Task {
            let result = await app.saveGameWorkout(workout)
            // The next game can start before this one is saved.
            if runner.workoutID == workout.request.id { saved = result }
        }
    }

    private func keepOpenGame(inBackground: Bool = false) {
        guard !runner.isPractice, runner.phase != .finished, let engine = runner.endedEngine,
              let game = app.gameWorkout(engine, id: runner.workoutID) else { return }
        app.keepOpenGame(game, inBackground: inBackground)
    }
}

private struct GameCanvas: View {
    @ObservedObject var frame: GameFrame

    var body: some View {
        Canvas(opaque: true) { context, size in
            GameScene.draw(frame.game, in: context, size: size)
        }
        .accessibilityHidden(true)
    }
}

private struct CircleButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(.black.opacity(0.35), in: Circle())
        }
        .accessibilityLabel(title)
    }
}

/// A dark glass card in the middle of the scene. When it's taller than the screen, as with the
/// results on a phone held sideways, it scrolls instead of being cut off.
private struct GamePanel<Content: View>: View {
    /// How wide the card gets on a phone held sideways.
    var widthSideways: CGFloat = 520
    @ViewBuilder let content: Content
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let isShort = verticalSizeClass == .compact
        let stack = VStack(spacing: isShort ? DesignTokens.spaceSM : DesignTokens.spaceMD) { content }
            .multilineTextAlignment(.center)
            .padding(isShort ? DesignTokens.spaceMD : DesignTokens.spaceLG)
        ViewThatFits(in: .vertical) {
            stack
            ScrollView { stack }.scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: isShort ? widthSideways : 420)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .environment(\.colorScheme, .dark)
        .padding(isShort ? DesignTokens.spaceSM : DesignTokens.spaceLG)
    }
}

private struct GameStartPanel: View {
    @ObservedObject var runner: GameRunner
    @ObservedObject var monitor: BluetoothFitnessMachine
    let connect: () -> Void

    var body: some View {
        VStack {
            Spacer()
            GamePanel {
                Text(runner.configuration.title).font(.title.weight(.bold))
                if let trip = runner.frame.game as? ExpeditionGame { Text(verbatim: "\(trip.level.requirement) · \(trip.level.difficulty.title)").font(.headline) }
                if runner.isReceiving {
                    Text(runner.configuration.machine.startPrompt).font(.title2)
                } else {
                    MonitorStatus(monitor: monitor, connect: connect)
                }
                #if DEBUG
                Button("Practice without a machine") { runner.practiceWatts = 150 }.font(.footnote)
                #endif
            }
        }
    }
}

private struct GamePausePanel: View {
    @ObservedObject var runner: GameRunner
    @ObservedObject var monitor: BluetoothFitnessMachine
    let connect: () -> Void

    var body: some View {
        GamePanel {
            Text("Paused").font(.title.weight(.bold))
            if runner.isReceiving {
                Button { runner.resume() } label: { Text("Resume").font(.headline).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else {
                MonitorStatus(monitor: monitor, connect: connect)
            }
            Button("End game", role: .destructive) { runner.end() }
        }
    }
}

private struct MonitorStatus: View {
    @ObservedObject var monitor: BluetoothFitnessMachine
    let connect: () -> Void

    var body: some View {
        switch monitor.state {
        case .scanning, .connecting:
            ProgressView("Connecting to monitor…")
        case .failed(let message):
            Text(message)
            connectButton
        case .idle, .connected:
            Text("Connect the machine’s monitor to play.")
            connectButton
        }
    }

    private var connectButton: some View {
        Button(action: connect) { Label("Connect the monitor", systemImage: "antenna.radiowaves.left.and.right").frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
    }
}

private struct GameResultPanel: View {
    @ObservedObject var runner: GameRunner
    let isBest: Bool
    let best: Int?
    let saved: WorkoutSaveResult?
    let retrySave: () -> Void
    let playAgain: () -> Void
    let playNext: () -> Void
    let close: () -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        GamePanel(widthSideways: 680) {
            if verticalSizeClass == .compact {
                // Sideways: how it went on the left, what's next on the right, so the buttons are all on screen.
                HStack(spacing: DesignTokens.spaceLG) {
                    VStack(spacing: DesignTokens.spaceXS) { outcome }.frame(maxWidth: .infinity)
                    VStack(spacing: DesignTokens.spaceSM) {
                        stats
                        saveStatus
                        nextButtons
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                outcome
                stats
                saveStatus
                nextButtons
            }
        }
    }

    @ViewBuilder
    private var outcome: some View {
        let game = runner.frame.game, kind = runner.configuration.kind
        Text(headline(game)).font(.title.weight(.bold))
        if let trip = game as? ExpeditionGame, trip.result != nil { TripStars(trip: trip) }
        if let result = game.result {
            Text((game as? ExpeditionGame)?.level.distance ?? kind.describe(result))
                .font(.system(size: 46, weight: .heavy, design: .rounded))
                .monospacedDigit()
            if isBest {
                Label(kind == .expedition ? "Best average yet: \(kind.describe(result))" : "New best", systemImage: "trophy.fill").font(.headline).foregroundStyle(.yellow)
            } else if let best {
                Text("Your best: \(kind.describe(best))").foregroundStyle(.secondary)
            }
        }
    }

    private var stats: some View {
        HStack(spacing: DesignTokens.spaceLG) {
            stat("Average", "\(Int(runner.averageWatts.rounded())) W")
            stat("Peak power", "\(Int(runner.peakWatts.rounded())) W")
            if runner.configuration.kind != .expedition { stat("Time", ActiveWorkoutView.clock(runner.frame.game.elapsed)) }
        }
    }

    @ViewBuilder
    private var saveStatus: some View {
        switch saved {
        case .saved:
            Label("Saved to your workouts", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(.green)
        case .failed(let error):
            Text(error).font(.subheadline)
            Button("Retry save", action: retrySave)
        case .noSets, nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var nextButtons: some View {
        if let next = runner.nextLevel {
            Button(action: playNext) {
                VStack(spacing: DesignTokens.spaceXXS) {
                    Text("Next: \(next.title)").font(.headline)
                    Text(next.requirement).font(.subheadline)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button("Play again", action: playAgain)
        } else {
            Button(action: playAgain) { Text(runner.configuration.kind == .hillClimb ? "Ride it again" : "Play again").font(.headline).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        Button("Done", action: close)
    }

    private func stat(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: DesignTokens.spaceXXS) {
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func headline(_ game: any PowerGame) -> LocalizedStringKey {
        guard game.isOver else { return "Game ended" }
        switch game {
        case is ExpeditionGame: return "Level complete!"
        case let game as GapJumperGame: return game.lives > 0 ? "You made it across town" : "Out of lives"
        case is HillClimbGame: return "Summit!"
        case let game as RocketLaunchGame: return game.fuel > 0 ? "Mission complete" : "Out of fuel"
        case let game as ZombieChaseGame: return game.survived ? "You made it to sunrise" : "The horde got you"
        case let game as LongshipGame:
            return game.place == 1 ? "Victory!" : "You finished \(GamePlace.text(game.place))"
        case is SlalomGame: return "Bottom of the run"
        default: return "Game ended"
        }
    }
}

/// The stars this trip earned, and its relics.
private struct TripStars: View {
    let trip: ExpeditionGame

    var body: some View {
        HStack(spacing: DesignTokens.spaceSM) {
            ForEach(ExpeditionGame.Star.allCases, id: \.self) { star in
                Image(systemName: trip.stars.contains(star) ? "star.fill" : "star")
                    .font(.largeTitle)
                    .foregroundStyle(trip.stars.contains(star) ? Color.yellow : .secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(trip.stars.count) of 3 stars")
        Text("\(trip.relics) of \(trip.challenges.count) relics").font(.headline)
    }
}

#if DEBUG
/// Stands in for the machine in development builds.
private struct PracticeSlider: View {
    @ObservedObject var runner: GameRunner

    var body: some View {
        if let watts = runner.practiceWatts {
            Slider(value: Binding(get: { watts }, set: { runner.practiceWatts = $0 }), in: 0...450)
                .padding(DesignTokens.spaceLG)
        }
    }
}
#endif
