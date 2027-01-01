import Foundation
import Combine
import HealthKit
import SwiftUI
import WatchConnectivity
import WatchKit

/// Streams heart rate to the iPhone while a workout runs on the phone.
/// The phone opens this app with a workout configuration (HKHealthStore.startWatchApp);
/// the workout session here only measures heart rate and is discarded at the end,
/// because the phone saves the workout (with these readings) to Apple Health.
@MainActor
final class HeartRateRelaySession: ObservableObject {
    static let shared = HeartRateRelaySession()

    @Published private(set) var isActive = false
    let health = WatchHealthSession()
    private var cancellable: AnyCancellable?
    private var startTask: Task<Void, Never>?
    private var isMirroring = false

    func start(configuration: HKWorkoutConfiguration) {
        guard startTask == nil, !isActive || health.startError != nil else { return }
        isActive = true
        health.reset()
        WatchModel.shared.activateIfNeeded()
        cancellable = health.$heartRateSample
            .compactMap { $0 }
            .removeDuplicates()
            .sink { [weak self] sample in
                Task { await self?.forward(sample) }
            }
        startTask = Task {
            defer { startTask = nil }
            await health.start(configuration: configuration, at: Date())
            guard !Task.isCancelled, isActive, health.startError == nil else { return }
            Self.send([HeartRateRelay.startedKey: true])
            let mirrored = await health.startMirroringHeartRate()
            if !Task.isCancelled, isActive { isMirroring = mirrored }
        }
    }

    private func forward(_ sample: HeartRateSample) async {
        guard isActive else { return }
        if isMirroring, await health.sendMirroredHeartRate(sample) { return }
        if isActive { Self.send(HeartRateRelay.message(for: sample)) }
    }

    /// Starts from a phone message (the watch app was already open).
    func start(activityType: UInt, locationType: Int) {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = HKWorkoutActivityType(rawValue: activityType) ?? .functionalStrengthTraining
        configuration.locationType = HKWorkoutSessionLocationType(rawValue: locationType) ?? .indoor
        start(configuration: configuration)
    }

    /// Live messages only: they need the phone nearby. sendMessage fails fast (and harmlessly) when it isn't.
    private static func send(_ message: [String: Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        isMirroring = false
        startTask?.cancel()
        cancellable = nil
        Task { await health.end(at: Date(), save: false) }
        WKInterfaceDevice.current().play(.stop)
    }
}

/// Receives the phone's "start a workout" launch.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// The app can be launched in the background by the phone, before any view exists:
    /// make sure the phone link is up so heart rate can be sent.
    func applicationDidFinishLaunching() {
        Task { @MainActor in WatchModel.shared.activateIfNeeded() }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in HeartRateRelaySession.shared.start(configuration: workoutConfiguration) }
    }
}

/// The iPhone's workout on the wrist: the weights to get ready and Start, the set or the rest that's left, and the reps
/// and weight to change. Also shows heart rate while it's measured for the iPhone.
struct HeartRateRelayView: View {
    @EnvironmentObject private var model: WatchModel
    @ObservedObject var relay: HeartRateRelaySession
    @ObservedObject var health: WatchHealthSession
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var editing: WatchInputsEdit?
    @State private var lastTap: Int?
    /// The rest whose end was already felt.
    @State private var endedRest: Date?
    @State private var lastRefresh = Date.distantPast

    init(relay: HeartRateRelaySession) {
        self.relay = relay
        self.health = relay.health
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: isLuminanceReduced ? 1 : 0.5)) { context in
            Group {
                if let workout = model.phoneWorkout {
                    content(workout, now: context.date)
                } else {
                    ScrollView { heartRate.frame(maxWidth: .infinity) }
                }
            }
            .onChange(of: context.date) { _, now in followRest(now) }
        }
        .onChange(of: model.phoneWorkout?.moment?.position) { _, position in
            // The set being changed is over.
            if position != nil, editing?.position != position { editing = nil }
        }
        .onChange(of: model.phoneWorkout == nil) { _, ended in if ended { editing = nil } }
        .sheet(item: $editing) { edit in
            WatchInputsEditor(edit: edit, units: units, fewestReps: isResting || model.phoneWorkout?.setup != nil ? 1 : 0,
                              inputs: inputsBinding(edit)) { now in
                guard isResting else { return nil }
                return model.phoneWorkout?.moment?.remaining(at: now)
            }
        }
    }

    private var units: UnitSystem { model.phoneWorkout?.units ?? model.units }
    private var isResting: Bool { model.phoneWorkout?.moment?.rest != nil }
    private var isBlocked: Bool { !model.phoneReachable || model.phoneWorkoutCommandPending }

    @ViewBuilder
    private func content(_ workout: WatchPhoneWorkout, now: Date) -> some View {
        if let seconds = workout.preparingSeconds {
            VStack(spacing: 6) {
                Text("Get ready").font(.headline)
                Text(seconds, format: .number).font(.system(.largeTitle, design: .rounded).monospacedDigit())
                Text(workout.exercise).font(.footnote).multilineTextAlignment(.center)
            }
        } else if let setup = workout.setup {
            VStack(spacing: 4) {
                WatchReadyView(exercises: setup.exercises, units: units, canStart: setup.canStart && !isBlocked,
                               inputs: { model.phoneInputs(at: $0, reported: $1) },
                               edit: { editing = $0 }, start: { model.startPhoneWorkout() })
                problem
            }
        } else if let moment = workout.moment, isLuminanceReduced {
            WatchDimmedMoment(moment: moment, name: workout.exercise, units: units, now: now)
        } else if let moment = workout.moment, let rest = moment.rest, !workout.isPaused {
            WatchRestView(moment: moment, name: workout.exercise, units: units, now: now,
                          inputs: model.phoneInputs(at: moment.position, reported: moment.inputs), isDisabled: isBlocked) {
                editing = WatchInputsEdit(position: moment.position, name: workout.exercise)
            } addRest: {
                model.addPhoneRest(15, until: rest.until)
            } skip: {
                if let command = workout.command { model.performPhoneWorkoutCommand(command) }
            } extra: {
                problem
                heartRate
            }
        } else {
            working(workout, now: now)
        }
    }

    private func working(_ workout: WatchPhoneWorkout, now: Date) -> some View {
        ScrollView {
            VStack(spacing: 6) {
                Text("Workout on iPhone").font(.footnote).foregroundStyle(.secondary)
                Text(workout.exercise).font(.headline)
                if let moment = workout.moment {
                    WatchSetCount(moment: moment).font(.footnote).foregroundStyle(.secondary)
                    if let remaining = moment.remaining(at: now) {
                        Text(WatchWorkoutView.clock(remaining)).font(.system(.title, design: .rounded).monospacedDigit())
                    }
                }
                if workout.isPaused {
                    Text("Paused").foregroundStyle(.yellow)
                } else if let command = workout.command {
                    if let moment = workout.moment {
                        let inputs = model.phoneInputs(at: moment.position, reported: shown(moment))
                        if !inputs.text(in: units).isEmpty {
                            WatchInputsButton(inputs: inputs, units: units) {
                                editing = WatchInputsEdit(position: moment.position, name: workout.exercise)
                            }
                            .disabled(!model.phoneReachable)
                        }
                    } else {
                        // An iPhone app from before the watch could change these.
                        if let reps = workout.reps { Text("\(reps) reps").font(.subheadline) }
                        if let weight = workout.weight { Text(weight).font(.subheadline) }
                    }
                    if model.phoneReachable, let tempo = workout.repTempo {
                        RepTempoDisplay(tempo: tempo)
                    }
                    if model.phoneReachable, let score = workout.distanceScore ?? workout.strengthTimeScore ?? workout.liveScore,
                       let value = score.displayValue(at: now) {
                        LabeledContent(score.title, value: value).font(.footnote).monospacedDigit()
                    }
                    Button(label(command.action)) { model.performPhoneWorkoutCommand(command) }
                        .buttonStyle(.borderedProminent)
                        .disabled(isBlocked)
                    if let moment = workout.moment {
                        WatchExerciseCue(exerciseID: moment.exerciseID)
                        if let next = moment.nextExerciseID {
                            Text("Next: \(ExerciseLibrary.bundled.exercise(id: next)?.name ?? next)")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                problem
                heartRate
            }
            .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var problem: some View {
        if !model.phoneReachable {
            Text("iPhone unavailable").font(.footnote).foregroundStyle(.secondary)
        } else if model.phoneWorkoutCommandFailed {
            Text("Check the current set before trying again.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var heartRate: some View {
        if relay.isActive {
            if let error = health.startError {
                Text("Couldn't measure: \(error)").font(.footnote).foregroundStyle(.secondary)
            } else {
                Label(health.heartRate.map { "\(Int($0)) bpm" } ?? "Measuring…", systemImage: "heart.fill")
                    .foregroundStyle(.red)
                    .monospacedDigit()
            }
            Button("Stop heart rate") { relay.stop() }.font(.footnote)
        }
    }

    // MARK: Reps and weight

    /// A set for as many reps as possible starts counting at zero.
    private func shown(_ moment: WorkoutMoment) -> SetInputs {
        var inputs = moment.inputs
        if inputs.reps == nil, moment.takesReps { inputs.reps = 0 }
        return inputs
    }

    private func reported(_ position: WorkoutPosition) -> SetInputs {
        if let moment = model.phoneWorkout?.moment, moment.position == position { return shown(moment) }
        let listed = model.phoneWorkout?.setup?.exercises.first { $0.position.block == position.block }
        guard let listed, listed.inputs.indices.contains(position.set) else { return SetInputs() }
        return listed.inputs[position.set]
    }

    private func inputsBinding(_ edit: WatchInputsEdit) -> Binding<SetInputs> {
        Binding(get: { model.phoneInputs(at: edit.position, reported: reported(edit.position)) },
                set: { model.changePhoneInputs(at: edit.position, to: $0, scope: edit.scope) })
    }

    // MARK: The end of a rest

    /// Taps on the last three seconds of a rest and at its end, and asks a locked iPhone to catch up.
    private func followRest(_ now: Date) {
        guard let workout = model.phoneWorkout, !workout.isPaused, let moment = workout.moment, let rest = moment.rest,
              let remaining = moment.remaining(at: now) else {
            lastTap = nil
            return
        }
        let second = Int(remaining.rounded(.up))
        if workout.tapsRest == true, (1...3).contains(second), second != lastTap {
            lastTap = second
            WKInterfaceDevice.current().play(.click)
        }
        guard remaining <= 0 else { return }
        if endedRest != rest.until {
            endedRest = rest.until
            lastTap = nil
            // Not for a rest that ended before this screen was open.
            if workout.tapsRest == true, now.timeIntervalSince(rest.until) < 5 { WKInterfaceDevice.current().play(.start) }
        }
        if now.timeIntervalSince(rest.until) > 0.7, now.timeIntervalSince(lastRefresh) > 4 {
            lastRefresh = now
            model.refreshPhoneWorkout()
        }
    }

    private func label(_ action: WatchPhoneWorkout.Command.Action) -> LocalizedStringKey {
        switch action {
        case .completeSet: "Done set"
        case .saveReps: "Save reps"
        case .endEarly: "End early"
        case .stopHold: "Stop"
        case .skipRest: "Start next set"
        }
    }
}
