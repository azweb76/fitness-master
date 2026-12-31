import SwiftUI
import UIKit

/// A bike ride, full screen: the trail, live numbers over it, and the start, pause and result panels.
struct BikeRidePlayView: View {
    let profileID: UUID
    let onClose: () -> Void

    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SpokenCoach.hapticsKey) private var workoutHaptics = true
    @StateObject private var runner: BikeRideRunner
    @State private var saved: WorkoutSaveResult?
    /// The workout behind the ride just finished.
    @State private var workout: WorkoutCheckpoint?

    init(plan: RidePlan, zone: HeartRateRange?, profileID: UUID, onClose: @escaping () -> Void) {
        self.profileID = profileID
        self.onClose = onClose
        _runner = StateObject(wrappedValue: BikeRideRunner(plan: plan, zone: zone))
    }

    var body: some View {
        ZStack {
            RideCanvas(frame: runner.frame, showsPacer: runner.showsPacer).ignoresSafeArea()
            VStack(spacing: 0) {
                RideHUD(frame: runner.frame, heartRate: training.allowsOwnerServices ? app.heartRate : nil, units: training.profile.units,
                        isRunning: runner.phase == .playing || runner.phase == .finished, showsPacer: runner.showsPacer)
                    // The numbers are big already. Any bigger and they'd cover the trail.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Spacer()
                if runner.phase == .playing {
                    RideControls(runner: runner, frame: runner.frame, drive: runner.drive, shifters: runner.drive.shifters)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                #if DEBUG
                if runner.phase == .playing, let watts = runner.practiceWatts {
                    Slider(value: Binding(get: { watts }, set: { runner.practiceWatts = $0 }), in: 0...450).padding(.horizontal, DesignTokens.spaceLG)
                }
                #endif
            }
            panel
        }
        .overlay(alignment: .topTrailing) { cornerButton.padding(DesignTokens.spaceSM) }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            runner.haptics = workoutHaptics
            runner.heartRate = { [heartRate = app.heartRate] in
                // An old reading says nothing about the hill you're on now.
                heartRate.latestWorkoutSample.flatMap { Date().timeIntervalSince($0.date) < 20 ? $0.bpm : nil }
            }
            runner.drive.heartRate = { [heartRate = app.heartRate] in heartRate.latestWorkoutSample }
            runner.open(profileID: profileID)
            UIApplication.shared.isIdleTimerDisabled = true
            startHeartRate()
        }
        .onDisappear {
            runner.pause()
            keepOpenRide()
            runner.close()
            app.openGameID = nil
            // A ride left unfinished counts as far as it got.
            Task { await app.saveInterruptedGames() }
            UIApplication.shared.isIdleTimerDisabled = false
            if app.activeWorkout == nil { app.heartRate.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: runner.open(profileID: profileID)
            case .inactive: runner.pause()
            case .background:
                runner.pause()
                keepOpenRide()
                runner.drive.disconnect()
            @unknown default: break
            }
        }
        .onChange(of: runner.phase) { _, phase in
            switch phase {
            case .paused: keepOpenRide()
            case .finished: finish()
            case .ready, .countdown, .playing: break
            }
        }
        .task(id: runner.phase == .playing) {
            guard runner.phase == .playing else { return }
            while (try? await Task.sleep(for: .seconds(30))) != nil { keepOpenRide(inBackground: true) }
        }
    }

    // MARK: Panels

    @ViewBuilder
    private var cornerButton: some View {
        switch runner.phase {
        case .playing: CircleButton(title: "Pause", symbol: "pause.fill") { runner.pause() }
        case .ready: CircleButton(title: "Close", symbol: "xmark", action: onClose)
        case .countdown, .paused, .finished: EmptyView()
        }
    }

    @ViewBuilder
    private var panel: some View {
        switch runner.phase {
        case .ready:
            VStack {
                Spacer()
                GamePanel {
                    Text(runner.frame.ride.plan.title).font(.title.weight(.bold))
                    RideDevices(drive: runner.drive, trainer: runner.drive.trainer, shifters: runner.drive.shifters, profileID: profileID)
                    #if DEBUG
                    Button("Practice without a trainer") { runner.practiceWatts = 150 }.font(.footnote)
                    #endif
                }
            }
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
            RidePausePanel(runner: runner, trainer: runner.drive.trainer, profileID: profileID)
        case .finished:
            RideResultPanel(ride: runner.frame.ride, units: training.profile.units, saved: saved,
                            retrySave: { if let workout { save(workout) } }, again: again, close: onClose)
        }
    }

    // MARK: Results

    private func again(_ seed: UInt64) {
        saved = nil
        workout = nil
        var plan = runner.frame.ride.plan
        plan.seed = seed
        runner.ride(plan)
        startHeartRate()
    }

    private func startHeartRate() {
        guard training.allowsOwnerServices, app.activeWorkout == nil, !app.heartRate.isRunning else { return }
        // The same indoor mode as a HIIT class.
        app.heartRate.start(kind: .hiit)
    }

    private func finish() {
        // The workout takes the heart rates with it, so they stop after it's made. A practice ride only stops them.
        defer { if app.activeWorkout == nil { app.heartRate.stop() } }
        guard !runner.isPractice else { return }
        let workout = app.gameWorkout(runner.engine, id: runner.workoutID)
        self.workout = workout
        if let workout { save(workout) }
    }

    private func save(_ workout: WorkoutCheckpoint) {
        Task {
            let result = await app.saveGameWorkout(workout)
            // The next ride can start before this one is saved.
            if runner.workoutID == workout.request.id { saved = result }
        }
    }

    private func keepOpenRide(inBackground: Bool = false) {
        guard !runner.isPractice, runner.phase != .finished, let engine = runner.endedEngine,
              let ride = app.gameWorkout(engine, id: runner.workoutID) else { return }
        app.keepOpenGame(ride, inBackground: inBackground)
    }
}

private struct RideCanvas: View {
    @ObservedObject var frame: RideFrame
    let showsPacer: Bool

    var body: some View {
        Canvas(opaque: true) { context, size in
            if frame.ride.plan.isAhead {
                RoadScene(ride: frame.ride, showsPacer: showsPacer).draw(in: context, size: size)
            } else {
                RideScene(ride: frame.ride, showsPacer: showsPacer).draw(in: context, size: size)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Which of the two devices is there, and what to do about the other.
private struct RideDevices: View {
    let drive: BikeDrive
    @ObservedObject var trainer: SmartTrainer
    @ObservedObject var shifters: RideShifters
    let profileID: UUID

    var body: some View {
        DeviceStatus(title: "Trainer", name: trainer.name, isConnected: trainer.state == .connected,
                     isWorking: trainer.state == .scanning || trainer.state == .connecting)
        DeviceStatus(title: "Zwift handlebar", name: shifters.name, isConnected: shifters.state == .connected,
                     isWorking: shifters.state == .scanning || shifters.state == .connecting)
        if trainer.state == .connected {
            Text("Start pedaling").font(.title2)
            if shifters.state != .connected {
                Text("Press a button on the handlebar to wake it, or shift on the screen.").font(.footnote).foregroundStyle(.secondary)
            }
        } else if case .failed(let message) = trainer.state {
            Text(message)
            Button { drive.connect(profileID: profileID, riderKilograms: drive.riderKilograms) } label: {
                Label("Connect again", systemImage: "antenna.radiowaves.left.and.right").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        } else if trainer.devices.count > 1 {
            Text("Which one is your trainer?")
            ForEach(trainer.devices) { device in
                Button(device.name) { trainer.pick(device) }.buttonStyle(.bordered)
            }
        } else {
            Text("Pedal to wake the trainer.").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct RidePausePanel: View {
    @ObservedObject var runner: BikeRideRunner
    @ObservedObject var trainer: SmartTrainer
    let profileID: UUID

    var body: some View {
        GamePanel {
            Text("Paused").font(.title.weight(.bold))
            if runner.isPractice || trainer.state == .connected {
                Button { runner.resume() } label: { Text("Resume").font(.headline).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else {
                RideDevices(drive: runner.drive, trainer: trainer, shifters: runner.drive.shifters, profileID: profileID)
            }
            Button("End ride", role: .destructive) { runner.end() }
        }
    }
}

private struct RideResultPanel: View {
    let ride: BikeRide
    let units: UnitSystem
    let saved: WorkoutSaveResult?
    let retrySave: () -> Void
    /// Rides the trail with this seed.
    let again: (UInt64) -> Void
    let close: () -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        GamePanel(widthSideways: 680) {
            if verticalSizeClass == .compact {
                HStack(spacing: DesignTokens.spaceLG) {
                    VStack(spacing: DesignTokens.spaceXS) { outcome }.frame(maxWidth: .infinity)
                    VStack(spacing: DesignTokens.spaceSM) { next }.frame(maxWidth: .infinity)
                }
            } else {
                outcome
                next
            }
        }
    }

    @ViewBuilder
    private var outcome: some View {
        Text(ride.isOver ? "Ride complete!" : "Ride ended").font(.title.weight(.bold))
        Text(units.distanceText(meters: ride.distance)).font(.system(size: 46, weight: .heavy, design: .rounded)).monospacedDigit()
        if ride.plan.goal == .intervals, ride.climbsDone > 0 {
            Text("\(ride.climbsHeld) of \(ride.climbsDone) climbs held").font(.headline)
        } else if let share = ride.zoneShare {
            Text("\("\(Int((share * 100).rounded()))%") of the steady part in Zone 2").font(.headline)
        }
        if let seconds = ride.pacerSeconds, let pacer = ride.pacer {
            let watts = Int(pacer.watts.rounded()), gap = ActiveWorkoutView.clock(abs(seconds))
            Text(seconds <= 0 ? "\(gap) ahead of the \(watts) W pacer" : "\(gap) behind the \(watts) W pacer").font(.subheadline).monospacedDigit()
        }
        if ride.rocksPassed > 0 {
            Text("\(ride.rocksPassed - ride.rocksHit) of \(ride.rocksPassed) rocks dodged").font(.subheadline)
        }
        ForEach(ride.laps.suffix(4), id: \.number) { lap in
            Text("Lap \(lap.number): \(ActiveWorkoutView.clock(lap.seconds)), \(Int(lap.watts.rounded())) W").font(.subheadline).monospacedDigit()
        }
        // One row, two rows or one below the other, whichever shows every number whole.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.spaceLG) { effort; road }
            VStack(spacing: DesignTokens.spaceSM) {
                HStack(spacing: DesignTokens.spaceLG) { effort }
                HStack(spacing: DesignTokens.spaceLG) { road }
            }
            VStack(spacing: DesignTokens.spaceSM) { effort; road }
        }
    }

    @ViewBuilder
    private var effort: some View {
        stat("Time", ActiveWorkoutView.clock(ride.elapsed))
        stat("Average", "\(Int(ride.averageWatts.rounded())) W")
    }

    @ViewBuilder
    private var road: some View {
        stat("Speed", units.speedText(ride.averageSpeed))
        stat("Climbed", units.climbText(ride.ascent))
    }

    @ViewBuilder
    private var next: some View {
        switch saved {
        case .saved:
            Label("Saved to your workouts", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(.green)
        case .failed(let error):
            Text(error).font(.subheadline)
            Button("Retry save", action: retrySave)
        case .noSets, nil:
            EmptyView()
        }
        Button { again(.random(in: .min ... .max)) } label: { Text("Ride a new trail").font(.headline).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        Button("Ride this trail again") { again(ride.plan.seed) }
        Button("Done", action: close)
    }

    private func stat(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: DesignTokens.spaceXXS) {
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
