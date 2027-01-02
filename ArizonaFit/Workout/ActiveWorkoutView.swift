import SwiftUI
import Combine
#if canImport(UIKit)
import UIKit
#endif

/// Full-screen guided workout: one exercise, one big number, one primary action.
struct ActiveWorkoutView: View {
    struct WatchControls {
        let connector: WatchConnector
        let workoutID: UUID
    }

    let library: ExerciseLibrary
    let units: UnitSystem
    /// Last logged sets for an exercise, for progression suggestions.
    let history: (String) -> [LoggedSet]
    private let historyFeedback: (String) -> WorkoutFeedback?
    private let feedbackWorkoutID: UUID?
    private let sourceWorkoutID: UUID?
    /// Called with the finished engine after the summary, or nil when discarded.
    let onClose: (WorkoutEngine?) -> Void

    @State private var engine: WorkoutEngine
    @State private var leadIn: WorkoutLeadIn?
    @State private var leadInSeconds = WorkoutLeadIn.seconds
    @State private var now = Date()
    @State private var repTempo: RepTempo?
    @State private var rpe: Int?
    /// Everything that opens over the workout goes through here, so two can't be asked for at once.
    @State private var sheets = SheetQueue<WorkoutSheet>()
    @State private var discardsOnClose = false
    @State private var liveActivity = WorkoutLiveActivity()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Why the weight or reps were suggested ("+5 lb: you hit every set last time").
    @State private var suggestionReason: String?
    /// What to lift in each exercise, worked out once from past workouts.
    @State private var suggestions: [String: ProgressionSuggestion] = [:]
    /// Today's readiness, for smart progression (nil without Health data).
    private let readiness: Readiness.Level?
    private let workingWeights: [String: Double]
    private let prefersSavedInputs: Bool
    /// Live heart rate from the watch or a Bluetooth strap (nil in the benchmark).
    private let heartRate: LiveHeartRate?
    private let watchControls: WatchControls?
    @StateObject private var bike = BluetoothFitnessMachine()
    @State private var bikeRecorder: FitnessMachineRecorder
    @State private var otherMachineRecorders: [RogueEchoMachine: FitnessMachineRecorder]
    @State private var echoPowerRecorder: EchoPowerRecorder
    @State private var echoEquipmentRecorder: EchoEquipmentRecorder
    @State private var cardioDistanceRecorder: CardioDistanceRecorder
    @State private var startedEquipmentPosition: WorkoutPosition?

    /// Skip the preview when the person already saw the exercises and pressed Start.
    private let startImmediately: Bool
    /// Hot-day water reminders: every this many minutes of workout time.
    private let waterEveryMinutes: Int?
    @State private var waterRemindersShown = 0
    @State private var showingWater = false
    /// Says the workout out loud when on (Settings, or the speaker button here).
    @StateObject private var coach = SpokenCoach()
    @AppStorage(SpokenCoach.enabledKey) private var coachOn = false
    @AppStorage(SpokenCoach.hapticsKey) private var workoutHaptics = true
    private let equipmentLocations: [EquipmentLocation]
    private let initialEquipmentLocationID: String?
    private let equipmentProfileID: UUID?
    private let initialEquipmentCanStart: Bool
    private let initialEquipmentChanges: [EquipmentPrescription.Change]
    private let selectEquipmentLocation: ((String) -> ActiveWorkoutRequest?)?
    private let movementFlags: MovementFlags
    private let previewProfile: TrainingProfile?
    private let usesOriginalMovements: Bool
    private let selectOriginalMovements: ((Bool) -> ActiveWorkoutRequest?)?
    @State private var previewRequest: ActiveWorkoutRequest?
    /// Exercises swapped to go easy on sore spots, shown on the preview.
    private let soreSpotChanges: [SoreSpotSwap.Change]
    /// High-impact exercises swapped for low-impact ones, shown on the preview.
    private let lowImpactChanges: [LowImpact.Change]
    private let spinalLoadChanges: [EquipmentPrescription.Change]
    private let isBenchmark: Bool
    /// Interval workouts tap the wrist at each change when the watch app is open.
    @State private var tapTracker = CoachTracker()
    /// The saved range for an existing workout-level target.
    private let zoneRange: HeartRateRange?
    private let maxHeartRate: Double?
    @State private var zoneCoach = ZoneCoach()
    @State private var zoneNudges = 0
    private let checkpoint: ((WorkoutEngine, Date) -> String?)?
    private let checkpointInBackground: ((WorkoutEngine, Date) async -> String?)?
    private let saveFinished: ((WorkoutEngine) async -> WorkoutSaveResult)?
    private let remainingSession: (() -> ProgramSession?)?
    private let isChallenge: Bool
    private let selectDuration: ((Int?) -> ActiveWorkoutRequest?)?
    private let durationFallback: ((Int) -> DailyCoach.Routine?)?
    private let startDurationFallback: ((DailyCoach.Routine) -> Void)?
    @State private var durationSelection: WorkoutDurationSelection?
    @State private var unavailableMinutes: Int?
    @State private var lastCheckpointAt = Date.distantPast
    @State private var checkpointError: String?
    @State private var completion: WorkoutSaveResult?
    @State private var savingWorkout = false
    @State private var confirmDiscardAfterFailure = false
    private let timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    init(plan: WorkoutPlan,
         initialEngine: WorkoutEngine? = nil,
         library: ExerciseLibrary = .bundled,
         units: UnitSystem,
         startImmediately: Bool = false,
         heartRate: LiveHeartRate? = nil,
         watchControls: WatchControls? = nil,
         readiness: Readiness.Level? = nil,
         history: @escaping (String) -> [LoggedSet] = { _ in [] },
         historyFeedback: @escaping (String) -> WorkoutFeedback? = { _ in nil },
         feedbackWorkoutID: UUID? = nil,
         sourceWorkoutID: UUID? = nil,
         workingWeights: [String: Double] = [:],
         prefersSavedInputs: Bool = false,
         waterEveryMinutes: Int? = nil,
         equipmentLocations: [EquipmentLocation] = [],
         equipmentLocationID: String? = nil,
         equipmentProfileID: UUID? = nil,
         equipmentCanStart: Bool = true,
         equipmentChanges: [EquipmentPrescription.Change] = [],
         selectEquipmentLocation: ((String) -> ActiveWorkoutRequest?)? = nil,
         movementFlags: MovementFlags = [],
         previewProfile: TrainingProfile? = nil,
         usesOriginalMovements: Bool = false,
         selectOriginalMovements: ((Bool) -> ActiveWorkoutRequest?)? = nil,
         soreSpotChanges: [SoreSpotSwap.Change] = [],
         lowImpactChanges: [LowImpact.Change] = [],
         spinalLoadChanges: [EquipmentPrescription.Change] = [],
         isBenchmark: Bool = false,
         zoneRange: HeartRateRange? = nil,
         maxHeartRate: Double? = nil,
         initialUnavailableDuration: Int? = nil,
         initialDuration: WorkoutDurationSelection? = nil,
         isChallenge: Bool = false,
         selectDuration: ((Int?) -> ActiveWorkoutRequest?)? = nil,
         durationFallback: ((Int) -> DailyCoach.Routine?)? = nil,
         startDurationFallback: ((DailyCoach.Routine) -> Void)? = nil,
         checkpoint: ((WorkoutEngine, Date) -> String?)? = nil,
         checkpointInBackground: ((WorkoutEngine, Date) async -> String?)? = nil,
         saveFinished: ((WorkoutEngine) async -> WorkoutSaveResult)? = nil,
         remainingSession: (() -> ProgramSession?)? = nil,
         onClose: @escaping (WorkoutEngine?) -> Void) {
        self.checkpoint = checkpoint
        self.checkpointInBackground = checkpointInBackground
        self.saveFinished = saveFinished
        self.remainingSession = remainingSession
        self.zoneRange = zoneRange
        self.maxHeartRate = maxHeartRate
        self.equipmentLocations = equipmentLocations
        initialEquipmentLocationID = equipmentLocationID
        self.equipmentProfileID = equipmentProfileID
        initialEquipmentChanges = equipmentChanges
        initialEquipmentCanStart = equipmentCanStart
        self.selectEquipmentLocation = selectEquipmentLocation
        self.movementFlags = movementFlags
        self.previewProfile = previewProfile
        self.usesOriginalMovements = usesOriginalMovements
        self.selectOriginalMovements = selectOriginalMovements
        self.soreSpotChanges = soreSpotChanges
        self.lowImpactChanges = lowImpactChanges
        self.spinalLoadChanges = spinalLoadChanges
        self.isBenchmark = isBenchmark
        self.workingWeights = workingWeights
        self.isChallenge = isChallenge
        self.selectDuration = selectDuration
        self.durationFallback = durationFallback
        self.startDurationFallback = startDurationFallback
        _durationSelection = State(initialValue: initialDuration)
        _unavailableMinutes = State(initialValue: initialUnavailableDuration)
        self.prefersSavedInputs = prefersSavedInputs
        self.waterEveryMinutes = waterEveryMinutes
        self.startImmediately = startImmediately
        self.heartRate = heartRate
        self.watchControls = watchControls
        self.readiness = readiness
        self.library = library
        self.units = units
        self.history = history
        self.historyFeedback = historyFeedback
        self.feedbackWorkoutID = feedbackWorkoutID
        self.sourceWorkoutID = sourceWorkoutID
        self.onClose = onClose
        _engine = State(initialValue: initialEngine ?? WorkoutEngine(plan: plan))
        _bikeRecorder = State(initialValue: FitnessMachineRecorder(summary: initialEngine?.indoorBikeSummary))
        _otherMachineRecorders = State(initialValue: initialEngine?.rogueMachineSummaries?.mapValues {
            FitnessMachineRecorder(summary: $0)
        } ?? [:])
        _echoPowerRecorder = State(initialValue: EchoPowerRecorder(samples: initialEngine?.echoPowerSamples ?? []))
        _echoEquipmentRecorder = State(initialValue: EchoEquipmentRecorder(samples: initialEngine?.echoEquipmentSamples ?? []))
        _cardioDistanceRecorder = State(initialValue: CardioDistanceRecorder(intervals: initialEngine?.cardioDistance ?? []))
    }

    var body: some View {
        NavigationStack {
            Group {
                switch engine.phase {
                case .notStarted:
                    if leadIn != nil {
                        gettingReady
                    } else {
                        WorkoutPreview(plan: engine.plan, library: library,
                                       equipment: workoutEquipmentLocation?.equipment ?? [],
                                       soreSpotChanges: previewRequest?.soreSpotChanges ?? soreSpotChanges,
                                       lowImpactChanges: previewRequest?.lowImpactChanges ?? lowImpactChanges,
                                       spinalLoadChanges: previewRequest?.spinalLoadChanges ?? spinalLoadChanges,
                                       equipmentLocations: equipmentLocations,
                                       equipmentLocation: equipmentLocationBinding,
                                       equipmentChanges: previewRequest?.equipmentChanges ?? initialEquipmentChanges,
                                       equipmentCanStart: previewRequest?.equipmentCanStart ?? initialEquipmentCanStart,
                                       durationPicker: durationPicker,
                                       movementFlags: movementFlags, originalMovements: originalMovementsBinding,
                                       setup: readySetup) {
                            beginLeadIn()
                        }
                    }
                case .working(let position, _):
                    if let pairing = currentEchoPairing, waitingForEcho {
                        VStack(spacing: DesignTokens.spaceMD) {
                            Text(LocalizedStringKey(pairing.machine.equipment.displayName)).font(.title2.bold())
                            echoConnectionPrompt
                        }
                        .padding()
                    } else {
                        workingView(position)
                    }
                case .resting(let next, _, let kind):
                    restingView(next: next, kind: kind)
                case .finished(let summary):
                    finishedView(summary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignTokens.groupedBackground.ignoresSafeArea())
            .navigationTitle(engine.isFinished ? "" : workoutTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) {
                if isRunning { progressBar }
            }
            .safeAreaInset(edge: .top) {
                if case .notStarted = engine.phase, waitingForEcho { echoConnectionPrompt }
                if coachOn, coach.playbackUnavailable, isRunning {
                    Label("Spoken cues couldn’t play.", systemImage: "speaker.slash")
                        .font(.footnote)
                        .padding(DesignTokens.spaceSM)
                        .background(.regularMaterial)
                }
                if showingWater, isRunning { waterBanner }
                if checkpointError != nil, isRunning {
                    Label("Workout recovery couldn’t be updated. The app will try again.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .padding(DesignTokens.spaceSM)
                        .frame(maxWidth: .infinity)
                        .background(.regularMaterial)
                }
            }
        }
        .onReceive(timer) { date in
            guard scenePhase != .background else { return }
            now = date
            if let leadIn, scenePhase == .active {
                let remaining = leadIn.remaining()
                if remaining == 0 {
                    self.leadIn = nil
                    startWorkout()
                    return
                }
                leadInSeconds = remaining
            }
            tickWorkout(at: date)
            updateLiveActivity(at: date)
            checkWaterReminder(at: date)
            if isRunning, date.timeIntervalSince(lastCheckpointAt) >= 15 { writeCheckpoint(at: date) }
            sendWatchTaps(at: date)
            checkZone(at: date)
            if coachOn {
                coach.update(engine: engine, now: date, units: units)
            }
        }
        .onChange(of: coachOn) { _, on in
            if !on { coach.stop() }
            else if isRunning {
                coach.resumePlayback()
                coach.update(engine: engine, now: Date(), units: units)
            }
        }
        .onChange(of: previewProfile) { _, _ in
            guard case .notStarted = engine.phase,
                  let locationID = previewRequest?.equipmentLocationID ?? initialEquipmentLocationID,
                  let request = selectEquipmentLocation?(locationID) else { return }
            updatePreview(request)
        }
        .sensoryFeedback(.warning, trigger: waterRemindersShown) { _, _ in workoutHaptics }
        .sensoryFeedback(.impact(weight: .medium), trigger: zoneNudges) { _, _ in workoutHaptics }
        .onChange(of: engine.currentPosition) { _, _ in prepareInputs() }
        .onChange(of: engine.activeRepTempoPosition) { _, position in
            if repTempo?.position != position { repTempo = nil }
        }
        .onChange(of: engine.isPaused) { _, paused in
            repTempo?.setPaused(workout: paused, at: engine.pausedAt ?? Date())
        }
        .onChange(of: watchWorkout, initial: true) { _, workout in
            guard let watchControls else { return }
            watchControls.connector.updatePhoneWorkout(workout, id: watchControls.workoutID, handlers: watchHandlers)
        }
        .onChange(of: engine, initial: true) { _, current in
            if current.isFinished {
                sheets.drop(.end, at: Date())
                bike.disconnect()
                finishIfNeeded()
            } else {
                updateLiveActivity(at: Date())
                writeCheckpoint(at: Date())
            }
        }
        .onAppear { liveActivity.observeHeartRate(heartRate) }
        .onReceive(heartRate?.receivedSamples ?? Empty<HeartRateSample, Never>().eraseToAnyPublisher()) { _ in
            guard scenePhase == .background, isRunning else { return }
            let date = Date()
            tickWorkout(at: date)
            persistBackgroundWorkout(at: date)
        }
        .onReceive(bike.$reading) { reading in
            guard let reading else {
                breakMachineContinuity()
                return
            }
            let isBackground = scenePhase == .background
            if isBackground, isRunning { tickWorkout(at: reading.date) }
            defer {
                if isBackground { persistBackgroundWorkout(at: reading.date) }
            }
            guard recordingMachine == bike.machine,
                  currentEchoPairing.map(isEchoConnected) ?? true else {
                breakMachineContinuity()
                return
            }
            if bike.machine == .bike { bikeRecorder.record(reading) }
            else { otherMachineRecorders[bike.machine, default: FitnessMachineRecorder()].record(reading) }
            if case .working(let position, let since) = engine.phase, reading.date >= since {
                if let watts = reading.metrics.powerWatts {
                    echoPowerRecorder.record(watts: watts, machine: bike.machine, position: position, at: reading.date)
                }
                echoEquipmentRecorder.record(machine: bike.machine, position: position, at: reading.date,
                                             cadenceRPM: reading.metrics.cadenceRPM, strokeRate: reading.metrics.strokesPerMinute,
                                             paceSecondsPer500Meters: reading.metrics.paceSecondsPer500Meters)
                if let distance = reading.metrics.distanceMeters {
                    cardioDistanceRecorder.record(meters: Double(distance), at: reading.date, position: position,
                                                  heartRate: heartRate?.latestWorkoutSample, maximumGap: 5)
                }
            }
        }
        .onChange(of: currentEchoPairing, initial: true) { previous, current in
            if previous != current, previous != nil {
                sheets.drop(.bikeConnection, at: Date())
                bike.disconnect()
            }
            if let current, scenePhase != .background || isRunning { bike.reconnect(current) }
        }
        .onChange(of: airBikePairing, initial: true) { previous, pairing in
            guard currentEchoPairing == nil else { return }
            // A plain air bike exercise: connect the last Echo Bike monitor, if there is one, with no taps.
            if let pairing {
                if scenePhase != .background || isRunning { bike.reconnect(pairing) }
            } else if previous != nil {
                bike.stopTrying()
            }
        }
        .onChange(of: hasAirBike) { _, available in
            if !available, currentEchoPairing == nil, bike.machine == .bike {
                sheets.drop(.bikeConnection, at: Date())
                bike.disconnect()
            }
        }
        .onChange(of: recordingMachine) { _, _ in breakMachineContinuity() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                writeCheckpoint(at: Date(), beforeSuspension: true)
                if !isRunning { bike.disconnect() }
            }
            if phase == .active {
                if let pairing = currentEchoPairing ?? airBikePairing { bike.reconnect(pairing) }
                if leadIn != nil { beginLeadIn() }
                if coachOn { coach.resumePlayback() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: WorkoutCommand.notification)) { note in
            guard let raw = note.userInfo?["command"] as? String, let command = WorkoutCommand(rawValue: raw) else { return }
            let at = Date()
            switch command {
            case .skipRest: engine.skipRest(at: at)
            case .addRest: engine.adjustRest(by: 30, at: at)
            case .pause: engine.pause(at: at)
            case .resume:
                if !waitingForEcho { engine.resume(at: at) }
            }
            updateLiveActivity(at: at)
        }
        .sensoryFeedback(.success, trigger: engine.finishedSetCount) { _, _ in workoutHaptics }
        .sensoryFeedback(.selection, trigger: leadInSeconds) { _, remaining in
            workoutHaptics && (1...3).contains(remaining)
        }
        .confirmationDialog("Discard unsaved workout?", isPresented: $confirmDiscardAfterFailure, titleVisibility: .visible) {
            Button("Discard workout", role: .destructive) { onClose(nil) }
        } message: {
            Text("Your completed sets will be removed from this saved session.")
        }
        .onAppear {
            setIdleTimerDisabled(true)
            prepareSuggestions()
            if startImmediately, leadIn == nil, case .notStarted = engine.phase {
                if !waitingForEcho { beginLeadIn() }
            } else if isRunning {
                prepareInputs()
            }
        }
        .onDisappear {
            if let watchControls { watchControls.connector.clearPhoneWorkout(id: watchControls.workoutID) }
            setIdleTimerDisabled(false)
            liveActivity.end()
            coach.stop()
            bike.disconnect()
        }
        .interactiveDismissDisabled()
        // Stands in for the system's dimming. Tapping that while a sheet is closing closes the whole workout.
        .accessibilityHidden(sheets.shown != nil)
        .overlay {
            if sheets.shown != nil {
                Color.black.opacity(0.2)
                    .ignoresSafeArea()
                    .onTapGesture(perform: closeSheet)
                    .accessibilityElement()
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { closeSheet() }
            }
        }
        .sheet(item: Binding(get: { sheets.request }, set: { if $0 == nil { closeSheet() } }), onDismiss: {
            if discardsOnClose {
                discardsOnClose = false
                onClose(nil)
            } else {
                sheets.didClose(at: Date())
            }
        }) { request in
            Group {
                switch request.sheet {
                case .end:
                    EndWorkoutSheet(onSave: {
                        engine.end(at: Date())
                        closeSheet()
                    }, onDiscard: {
                        // The workout closes once this sheet has, so the two don't close over each other.
                        discardsOnClose = true
                        closeSheet()
                    }, onKeepGoing: closeSheet)
                case .exercise(let exercise):
                    ExerciseDetailSheet(exercise: exercise, workoutStatus: formWorkoutStatus)
                        .environment(\.exerciseSwap, exerciseSwap(for: exercise))
                case .chooseExercise:
                    ExerciseChoiceView(engine: engine, library: library) { block in
                        engine.chooseExercise(block: block, at: Date())
                        closeSheet()
                    }
                case .bikeConnection:
                    FitnessMachineConnectionView(bike: bike, machine: currentEchoPairing?.machine ?? .bike,
                                                 pairing: currentEchoPairing)
                }
            }
            .presentationBackgroundInteraction(.enabled)
        }
        .environment(\.exerciseLocationID, previewRequest?.equipmentLocationID ?? initialEquipmentLocationID)
    }

    private enum WorkoutSheet: Equatable {
        case end
        case exercise(Exercise)
        case chooseExercise
        case bikeConnection
    }

    private func show(_ sheet: WorkoutSheet) { sheets.show(sheet, at: Date()) }

    private func closeSheet() { sheets.close(at: Date()) }

    private var hasAirBike: Bool {
        saveFinished != nil && !isBenchmark && engine.plan.blocks.contains { $0.exerciseID == "air-bike" }
    }

    private var workoutEquipmentLocation: EquipmentLocation? {
        let locationID = previewRequest?.equipmentLocationID ?? initialEquipmentLocationID
        return equipmentLocations.first { $0.id == locationID }
    }

    /// The exercise's name during a workout opens it to edit, in a sheet over the running workout.
    private func opensExercise<Content: View>(_ exercise: Exercise?, @ViewBuilder label: () -> Content) -> some View {
        Button { if let exercise { show(.exercise(exercise)) } } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .disabled(exercise == nil)
            .accessibilityHint("Edit exercise")
    }

    private func exerciseSwap(for exercise: Exercise) -> ExerciseSwap? {
        guard !isBenchmark, isRunning, engine.canSwap(exercise) else { return nil }
        return ExerciseSwap(original: exercise) { alternate in
            let reps = engine.currentSet?.target.prescribedReps
            let found = prefersSavedInputs ? nil : suggestion(for: alternate, plannedReps: reps)
            let last = history(alternate.id).compactMap { $0.result?.weight }.max()
            if engine.swap(exercise, for: alternate,
                           startingWeight: found?.weight ?? workingWeights[alternate.id] ?? last ?? units.fallbackWeight,
                           at: Date()) {
                suggestions[alternate.id] = found
                prepareInputs()
                updateWatch()
            }
            closeSheet()
        }
    }

    private func exerciseName(_ id: String) -> String {
        library.exercise(id: id)?.name ?? id
    }

    private func echoMachine(for exerciseID: String) -> RogueEchoMachine? {
        guard saveFinished != nil, !isBenchmark, equipmentProfileID != nil,
              let location = workoutEquipmentLocation else { return nil }
        return RogueEchoMachine.required(for: exerciseID, equipment: location.equipment)
    }

    private var currentEchoPairing: RogueEchoPairing? {
        guard let equipmentProfileID, let location = workoutEquipmentLocation,
              let block = engine.currentBlock, let machine = echoMachine(for: block.exerciseID) else { return nil }
        return RogueEchoPairing(profileID: equipmentProfileID, locationID: location.id, machine: machine)
    }

    /// For a plain air bike exercise: the Echo Bike pairing, so the last bike monitor this person connected is
    /// found again. Nothing happens if they've never connected one.
    private var airBikePairing: RogueEchoPairing? {
        guard hasAirBike, engine.currentBlock?.exerciseID == RogueEchoMachine.bike.genericExerciseID,
              let equipmentProfileID, let location = workoutEquipmentLocation else { return nil }
        return RogueEchoPairing(profileID: equipmentProfileID, locationID: location.id, machine: .bike)
    }

    private func isEchoConnected(_ pairing: RogueEchoPairing) -> Bool {
        guard let saved = pairing.device(), let connected = bike.connectedDeviceID else { return false }
        return bike.machine == pairing.machine && connected == saved.id
    }

    private var waitingForEcho: Bool {
        guard let pairing = currentEchoPairing, !isEchoConnected(pairing) else { return false }
        if case .working(let position, _) = engine.phase { return position != startedEquipmentPosition }
        if case .notStarted = engine.phase { return true }
        return false
    }

    private var recordingMachine: RogueEchoMachine? {
        guard !engine.isPaused, case .working = engine.phase else { return nil }
        if let currentEchoPairing { return currentEchoPairing.machine }
        return engine.currentBlock?.exerciseID == "air-bike" ? .bike : nil
    }

    private var liveWorkoutScore: LiveWorkoutScore? {
        guard !engine.isPaused, !waitingForEcho, case .working(let position, let startedAt) = engine.phase,
              let exercise = library.exercise(id: engine.plan.blocks[position.block].exerciseID) else { return nil }
        if exercise.kind == .cardio {
            guard let recordingMachine, bike.state == .connected, bike.machine == recordingMachine,
                  currentEchoPairing.map(isEchoConnected) ?? true else { return nil }
            return cardioDistanceRecorder.liveScore(position: position, startedAt: startedAt, now: now,
                                                    heartRate: heartRate?.latestWorkoutSample, units: units)
        }
        guard let weight = engine.inputs(at: position, library: library).weight, weight > 0 else { return nil }
        return .strengthTime(weight: weight, units: units, startedAt: startedAt)
    }

    private var echoConnectionPrompt: some View {
        VStack(spacing: DesignTokens.spaceXS) {
            if bike.state == .connecting || bike.state == .scanning {
                ProgressView("Connecting to monitor…")
            } else {
                Text("Connect the monitor to start the timer.").foregroundStyle(.secondary)
            }
            Button("Bluetooth connection", systemImage: "antenna.radiowaves.left.and.right") {
                show(.bikeConnection)
            }
        }
        .font(.subheadline)
        .padding(DesignTokens.spaceSM)
    }

    private func breakMachineContinuity() {
        bikeRecorder.breakContinuity()
        for machine in RogueEchoMachine.allCases { otherMachineRecorders[machine]?.breakContinuity() }
        echoPowerRecorder.breakContinuity()
        echoEquipmentRecorder.breakContinuity()
        cardioDistanceRecorder.breakContinuity()
    }

    private func tickWorkout(at date: Date) {
        let alreadyStarted = startedEquipmentPosition
        let blocks = engine.plan.blocks
        let connectedMachine = currentEchoPairing.flatMap { isEchoConnected($0) ? $0.machine : nil }
        let equipment = workoutEquipmentLocation?.equipment ?? []
        let usesEcho = saveFinished != nil && !isBenchmark && equipmentProfileID != nil
        engine.tick(now: date) { position in
            guard usesEcho, position != alreadyStarted,
                  let machine = RogueEchoMachine.required(for: blocks[position.block].exerciseID, equipment: equipment)
            else { return true }
            return connectedMachine == machine
        }
        if case .working(let position, _) = engine.phase, let pairing = currentEchoPairing,
           connectedMachine == pairing.machine, !engine.isPaused {
            startedEquipmentPosition = position
        }
    }

    private var snapshotWithMachineMetrics: WorkoutEngine {
        var snapshot = engine
        snapshot.indoorBikeSummary = bikeRecorder.summary
        let summaries = otherMachineRecorders.compactMapValues(\.summary)
        snapshot.rogueMachineSummaries = summaries.isEmpty ? nil : summaries
        snapshot.echoPowerSamples = echoPowerRecorder.samples.isEmpty ? nil : echoPowerRecorder.samples
        snapshot.echoEquipmentSamples = echoEquipmentRecorder.samples.isEmpty ? nil : echoEquipmentRecorder.samples
        snapshot.cardioDistance = cardioDistanceRecorder.intervals.isEmpty ? nil : cardioDistanceRecorder.intervals
        return snapshot
    }

    private var formWorkoutStatus: String? {
        guard isRunning else { return nil }
        if engine.isPaused { return String(localized: "Workout paused") }
        if let remaining = engine.remainingSeconds(at: now) {
            return String(localized: "\(Self.clock(remaining)) remaining")
        }
        if let elapsed = engine.elapsedSeconds(at: now) {
            return String(localized: "\(Self.clock(elapsed)) elapsed")
        }
        return String(localized: "Workout in progress")
    }

    private var workoutTitle: String {
        durationSelection?.reason.isShortened == true ? String(localized: "Shortened workout") : engine.plan.title
    }

    private var equipmentLocationBinding: Binding<String>? {
        guard let initialEquipmentLocationID, let selectEquipmentLocation else { return nil }
        return Binding(
            get: { previewRequest?.equipmentLocationID ?? initialEquipmentLocationID },
            set: { id in
                let minutes = unavailableMinutes ?? durationSelection?.selectedMinutes
                guard let request = selectEquipmentLocation(id) else { return }
                updatePreview(request)
                if let minutes, request.durationSelection?.selectedMinutes != minutes {
                    if let resized = selectDuration?(minutes) {
                        updatePreview(resized)
                    } else {
                        unavailableMinutes = minutes
                    }
                }
            }
        )
    }

    private var originalMovementsBinding: Binding<Bool>? {
        guard !movementFlags.isEmpty, let selectOriginalMovements else { return nil }
        return Binding(get: { previewRequest?.useOriginalMovements ?? usesOriginalMovements }, set: { enabled in
            if let request = selectOriginalMovements(enabled) { updatePreview(request) }
        })
    }

    private func updatePreview(_ request: ActiveWorkoutRequest) {
        previewRequest = request
        durationSelection = request.durationSelection
        unavailableMinutes = request.unavailableDurationMinutes
        var rebuilt = WorkoutEngine(plan: request.plan)
        rebuilt.keepInputs(from: engine)
        engine = rebuilt
        prepareSuggestions()
    }

    private var durationPicker: WorkoutDurationPicker? {
        guard let selectDuration else { return nil }
        return WorkoutDurationPicker(
            selection: durationSelection, unavailableMinutes: unavailableMinutes,
            isChallenge: isChallenge, fallback: unavailableMinutes.flatMap { durationFallback?($0) },
            onSelect: { minutes in
                if let request = selectDuration(minutes) {
                    updatePreview(request)
                } else {
                    unavailableMinutes = minutes
                }
            }, onFallback: { routine in startDurationFallback?(routine) })
    }

    private func writeCheckpoint(at date: Date, beforeSuspension: Bool = false) {
        guard isRunning, let checkpoint else { return }
        lastCheckpointAt = date
        let snapshot = snapshotWithMachineMetrics
        if !beforeSuspension, let checkpointInBackground {
            Task {
                guard lastCheckpointAt == date, isRunning else { return }
                let error = await checkpointInBackground(snapshot, date)
                if lastCheckpointAt == date, isRunning { checkpointError = error }
            }
        } else {
            checkpointError = checkpoint(snapshot, date)
        }
    }

    private func persistBackgroundWorkout(at date: Date) {
        // With the iPhone locked the screen isn't drawn, so nothing else tells the watch that a rest began or ended.
        updateWatch()
        updateLiveActivity(at: date)
        if engine.isFinished {
            finishIfNeeded()
            // A Bluetooth notification can reach this method while its reading is still being published.
            Task { bike.disconnect() }
        } else if date.timeIntervalSince(lastCheckpointAt) >= 15 {
            writeCheckpoint(at: date, beforeSuspension: true)
        }
    }

    private func finishIfNeeded() {
        guard completion == nil, !savingWorkout, let saveFinished else { return }
        savingWorkout = true
        let finished = snapshotWithMachineMetrics
        Task {
            completion = await saveFinished(finished)
            savingWorkout = false
        }
    }

    @ViewBuilder
    private func finishedView(_ summary: WorkoutSummary) -> some View {
        if saveFinished == nil {
            WorkoutSummaryView(summary: summary, title: engine.plan.title, units: units, amrap: engine.amrapResult) {
                onClose(engine)
            }
        } else {
            switch completion {
            case .saved(let celebration):
                WorkoutSummaryView(summary: summary, title: engine.plan.title, units: units,
                                   amrap: engine.amrapResult, celebration: celebration,
                                   partialSession: remainingSession?(), feedbackWorkoutID: feedbackWorkoutID,
                                   reviewTargets: WorkoutTargetReviewButton(changes: WorkoutTargetChange.changes(in: engine),
                                                                           units: units, sourceWorkoutID: sourceWorkoutID),
                                   indoorBikeSummary: bikeRecorder.summary,
                                   indoorBikeName: hasAirBike ? exerciseName(RogueEchoMachine.bike.genericExerciseID)
                                       : exerciseName(RogueEchoMachine.bike.exerciseID),
                                   rogueMachineSummaries: otherMachineRecorders.compactMapValues(\.summary)) {
                    onClose(engine)
                }
            case .noSets:
                VStack(spacing: DesignTokens.spaceMD) {
                    Text("No sets were saved").font(.headline)
                    Button("Done") { onClose(engine) }.buttonStyle(.borderedProminent)
                }
                .padding()
            case .failed(let error):
                ScrollView {
                    VStack(spacing: DesignTokens.spaceMD) {
                        Text("Couldn’t save workout").font(.headline)
                        Text(error).foregroundStyle(.secondary)
                        Button("Retry save") {
                            completion = nil
                            finishIfNeeded()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Discard workout", role: .destructive) { confirmDiscardAfterFailure = true }
                    }
                    .multilineTextAlignment(.center)
                    .padding()
                }
            case nil:
                ProgressView("Saving workout…")
            }
        }
    }

    // MARK: Working

    @ViewBuilder
    private func workingView(_ position: WorkoutPosition) -> some View {
        if isLandscapePhone { sidewaysWorkingView(position) } else { uprightWorkingView(position) }
    }

    /// A phone turned sideways: the clock or reps on the left, the machine or logging on the right, and the main
    /// button always on screen. Either side scrolls by itself if it's too tall, such as with very large text.
    private func sidewaysWorkingView(_ position: WorkoutPosition) -> some View {
        let block = engine.plan.blocks[position.block]
        let planned = block.sets[position.set]
        let exercise = library.exercise(id: block.exerciseID)
        return HStack(spacing: DesignTokens.spaceLG) {
            scrollsIfTall {
                VStack(spacing: DesignTokens.spaceXS) {
                    if let left = engine.capRemainingSeconds(at: now) {
                        IntervalClock(seconds: left, caption: "left in the AMRAP", isCompact: true)
                    }
                    opensExercise(exercise) {
                        ExerciseHeader(exercise: exercise, name: exerciseName(block.exerciseID), section: block.section,
                                       setNumber: position.set + 1, setCount: block.sets.count,
                                       progressText: engine.intervalProgress.map(Self.progressText) ?? stationProgress(position),
                                       station: block.label, isCompact: true)
                    }
                    targetDisplay(position, isCompact: true)
                    // The bar below already names what comes next in an AMRAP.
                    if engine.plan.interval?.format != .amrap, let note = supersetNote(position) {
                        Label(note, systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(DesignTokens.accent)
                    }
                    if engine.activeRepTempoPosition == position {
                        RepTempoControls(position: position, targetReps: engine.target(at: position).prescribedReps, canStart: !engine.isPaused,
                                         isCompact: true, tempo: $repTempo, playCue: PhoneRepTempoCue.play)
                    }
                    if let score = liveWorkoutScore, let value = score.displayValue(at: now) {
                        HStack(spacing: DesignTokens.spaceXS) {
                            Text(score.title).foregroundStyle(.secondary)
                            Text(value).monospacedDigit()
                        }
                        .font(.footnote)
                        .accessibilityElement(children: .combine)
                    }
                    setNotes(planned, exercise: exercise)
                }
                .frame(maxWidth: .infinity)
            }
            VStack(spacing: DesignTokens.spaceXS) {
                scrollsIfTall {
                    VStack(spacing: DesignTokens.spaceXS) {
                        wattTarget(position)
                        machineStatus
                        if takesInputs(planned.target, exercise: exercise) { setEntry(position, exercise: exercise) }
                        if !needsRepEntry(planned.target) { cue(exercise, target: planned.target) }
                    }
                    .frame(maxWidth: .infinity)
                }
                completeButton(target: planned.target)
                HStack {
                    Button("Skip set") { engine.skipSet(at: Date()) }
                    Spacer()
                    if canChooseExercise {
                        chooseExerciseButton
                        Spacer()
                    }
                    if canAddTime {
                        addTimeMenu
                        Spacer()
                    }
                    addSetButton
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .disabled(engine.isPaused)
            }
            .frame(maxWidth: 420)
        }
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.vertical, DesignTokens.spaceXS)
    }

    /// Centered when it fits, and scrolling when it doesn't.
    private func scrollsIfTall(@ViewBuilder _ content: () -> some View) -> some View {
        let content = content()
        return ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxHeight: .infinity)
    }

    private var canAddTime: Bool { !isBenchmark && engine.canExtendCurrentTimedSet }

    private var addTimeMenu: some View {
        Menu {
            Button("Add 1 minute") { addExerciseTime(60) }
            Button("Add 5 minutes") { addExerciseTime(300) }
        } label: {
            Label("Add time", systemImage: "plus.circle")
        }
    }

    /// The watts to hold on a machine that reports them, which can be set and changed on the way.
    @ViewBuilder
    private func wattTarget(_ position: WorkoutPosition) -> some View {
        if !isBenchmark, !engine.isPaused, let machine = WattTarget.machine(for: engine.plan.blocks[position.block].exerciseID) {
            let isLive = bike.state == .connected && bike.machine == recordingMachine
            let reading = bike.reading.flatMap { isLive && now.timeIntervalSince($0.date) <= 5 ? $0 : nil }
            WattTargetCard(target: Binding(get: { engine.plan.blocks[position.block].wattTarget },
                                           set: { engine.setWattTarget($0, forBlock: position.block) }),
                           machine: machine, targetNow: engine.targetWatts(at: now), watts: reading?.metrics.powerWatts)
        }
    }

    /// Live numbers from the connected machine, or a way to connect it.
    @ViewBuilder
    private var machineStatus: some View {
        if !engine.isPaused, let recordingMachine {
            if bike.state == .connected, bike.machine == recordingMachine {
                if let reading = bike.reading, now.timeIntervalSince(reading.date) <= 5 {
                    FitnessMachineMetricsView(data: reading.metrics, units: units, isCompact: isLandscapePhone).fmCard()
                } else {
                    Text("Waiting for workout data. Start moving on the machine.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if case .failed = bike.state {
                Button("Reconnect monitor", systemImage: "antenna.radiowaves.left.and.right") { show(.bikeConnection) }
                    .font(.subheadline)
            }
        }
    }

    @ViewBuilder
    private func setNotes(_ planned: PlannedSet, exercise: Exercise?) -> some View {
        if exercise?.kind == .cardio, let targetRPE = planned.targetRPE {
            Text("Target RPE \(targetRPE) out of 10")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        if let left = engine.windowRemainingSeconds(at: now) {
            Text("\(Self.clock(left)) left in this minute")
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(left <= 10 ? DesignTokens.partial : .secondary)
        }
    }

    @ViewBuilder
    private func cue(_ exercise: Exercise?, target: SetTarget) -> some View {
        if isBenchmark, BenchmarkTest.runWalk12.matches(exerciseID: exercise?.id ?? "", target: target) {
            Text(exercise?.id ?? "" == ExerciseLibrary.ID.briskWalk
                 ? "Walk for the full 12 minutes."
                 : "Run, walk, or alternate for the full 12 minutes.")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else if let cue = exercise?.cues.first {
            Text(cue)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func completeButton(target: SetTarget) -> some View {
        Button {
            completeSet(target: target)
        } label: {
            Text(primaryLabel(target))
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(engine.isPaused)
    }

    private var canChooseExercise: Bool { !isBenchmark && !engine.exerciseChoices.isEmpty }

    private var chooseExerciseButton: some View {
        Button("Switch", systemImage: "arrow.left.arrow.right") { show(.chooseExercise) }
            .accessibilityLabel("Choose another exercise")
    }

    @ViewBuilder
    private var addSetButton: some View {
        if !engine.isInUnlimitedRounds, engine.plan.interval?.format != .amrap {
            Button(engine.isInSuperset ? "Add a round" : "Add a set", systemImage: "plus.circle") {
                engine.addRound()
            }
        }
    }

    @ViewBuilder
    private func uprightWorkingView(_ position: WorkoutPosition) -> some View {
        let block = engine.plan.blocks[position.block]
        let planned = block.sets[position.set]
        let exercise = library.exercise(id: block.exerciseID)
        if usesSideBySide {
            // iPad: big number on the left, logging on the right.
            ScrollView {
                HStack(alignment: .center, spacing: DesignTokens.spaceXL) {
                    uprightHeader(position, spacing: DesignTokens.spaceLG).frame(maxWidth: .infinity)
                    VStack(spacing: DesignTokens.spaceLG) {
                        if takesInputs(planned.target, exercise: exercise) { setEntry(position, exercise: exercise) }
                        cue(exercise, target: planned.target)
                        uprightButtons(target: planned.target)
                    }
                    .frame(maxWidth: 420)
                }
                .padding(DesignTokens.spaceXL)
            }
        } else {
            // The buttons stay on screen. The rest takes its full size when it fits above them, tightens up when it
            // doesn't, and scrolls if it's still too tall.
            VStack(spacing: 0) {
                ViewThatFits(in: .vertical) {
                    uprightContent(position, isTight: false)
                    uprightContent(position, isTight: true)
                    ScrollView { uprightContent(position, isTight: true) }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                uprightButtons(target: planned.target)
                    .padding(.horizontal, DesignTokens.spaceMD)
                    .padding(.vertical, DesignTokens.spaceXS)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    private func uprightContent(_ position: WorkoutPosition, isTight: Bool) -> some View {
        let block = engine.plan.blocks[position.block], target = block.sets[position.set].target
        let exercise = library.exercise(id: block.exerciseID)
        let spacing = isTight ? DesignTokens.spaceSM : DesignTokens.spaceLG
        return VStack(spacing: spacing) {
            uprightHeader(position, spacing: spacing, isTight: isTight)
            if takesInputs(target, exercise: exercise) { setEntry(position, exercise: exercise) }
            cue(exercise, target: target)
        }
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.vertical, isTight ? DesignTokens.spaceXS : DesignTokens.spaceMD)
        .frame(maxWidth: .infinity)
    }

    private func uprightButtons(target: SetTarget) -> some View {
        VStack(spacing: DesignTokens.spaceSM) {
            completeButton(target: target)
            HStack {
                Button("Skip set") { engine.skipSet(at: Date()) }
                Spacer()
                if canChooseExercise {
                    chooseExerciseButton
                    Spacer()
                }
                addSetButton
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .disabled(engine.isPaused)
        }
        .padding(.horizontal, DesignTokens.spaceMD)
    }

    private func uprightHeader(_ position: WorkoutPosition, spacing: CGFloat, isTight: Bool = false) -> some View {
        let block = engine.plan.blocks[position.block]
        let planned = block.sets[position.set]
        let exercise = library.exercise(id: block.exerciseID)
        return VStack(spacing: spacing) {
            if let left = engine.capRemainingSeconds(at: now) {
                IntervalClock(seconds: left, caption: "left in the AMRAP", isCompact: isTight)
            }
            opensExercise(exercise) {
                ExerciseHeader(exercise: exercise, name: exerciseName(block.exerciseID), section: block.section,
                               setNumber: position.set + 1, setCount: block.sets.count,
                               progressText: engine.intervalProgress.map(Self.progressText) ?? stationProgress(position),
                               station: block.label, isCompact: isTight)
            }
            if let note = supersetNote(position) {
                Label(note, systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DesignTokens.accent)
            }
            targetDisplay(position, isCompact: isTight && engine.capRemainingSeconds(at: now) != nil)
            if canAddTime { addTimeMenu.buttonStyle(.bordered) }
            if engine.activeRepTempoPosition == position {
                RepTempoControls(position: position, targetReps: engine.target(at: position).prescribedReps, canStart: !engine.isPaused,
                                 tempo: $repTempo, playCue: PhoneRepTempoCue.play)
            }
            if let score = liveWorkoutScore, let value = score.displayValue(at: now) {
                LabeledContent(score.title, value: value)
                    .monospacedDigit()
                    .fmCard()
            }
            wattTarget(position)
            machineStatus
            setNotes(planned, exercise: exercise)
        }
    }

    @ViewBuilder
    private func targetDisplay(_ position: WorkoutPosition, isCompact: Bool = false) -> some View {
        let target = engine.target(at: position)
        let weight = engine.inputs(at: position, library: library).weight.map { "\(Self.number($0)) \(units.weightUnit)" }
        VStack(spacing: DesignTokens.spaceXXS) {
            switch target {
            case .reps(let count):
                // On one line where height is short.
                let layout = isCompact ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: DesignTokens.spaceXS))
                    : AnyLayout(VStackLayout(spacing: DesignTokens.spaceXXS))
                layout {
                    BigNumber(text: "\(count)")
                    Group {
                        if let weight { Text("reps at \(weight)") } else { Text("reps") }
                    }
                    .font(.title3).foregroundStyle(.secondary)
                }
            case .maxReps:
                BigNumber(text: "Max")
                Text("as many good reps as you can").font(.title3).foregroundStyle(.secondary)
            case .duration, .repsInTime:
                BigNumber(text: Self.clock(engine.remainingSeconds(at: now) ?? 0))
                Text(target.isRepsInTime ? "count your reps" : "remaining").font(.title3).foregroundStyle(.secondary)
            case .maxDuration:
                BigNumber(text: Self.clock(engine.elapsedSeconds(at: now) ?? 0))
                Text("hold as long as you can").font(.title3).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Reps done and the weight used. A timed set with weights, like a carry, has only the weight.
    private func setEntry(_ position: WorkoutPosition, exercise: Exercise?) -> some View {
        let takesReps = needsRepEntry(engine.plan.blocks[position.block].sets[position.set].target)
        return VStack(spacing: DesignTokens.spaceSM) {
            SetInputSteppers(inputs: inputsBinding(position), units: units, repsTitle: "Reps done", fewestReps: 0)
            if let suggestionReason {
                Label(suggestionReason, systemImage: "wand.and.stars")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if takesReps {
                // "How many more could you have done?" stored as RPE (10 − reps in reserve).
                Picker("Reps left", selection: $rpe) {
                    Text("Reps left?").tag(Int?.none)
                    Text("0 more (all out)").tag(Int?.some(10))
                    Text("1 more").tag(Int?.some(9))
                    Text("2 more").tag(Int?.some(8))
                    Text("3+ more").tag(Int?.some(7))
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .fmCard()
    }

    // MARK: Resting

    @ViewBuilder
    private func restingView(next: WorkoutPosition, kind: Recovery.Kind) -> some View {
        let block = engine.plan.blocks[next.block]
        let exercise = library.exercise(id: block.exerciseID)
        let planned = block.sets[next.set]
        let inputs = engine.inputs(at: next, library: library)
        let moment = WorkoutMoment(engine, library: library)
        let clockSide = VStack(spacing: isLandscapePhone ? DesignTokens.spaceXS : DesignTokens.spaceMD) {
            if let left = engine.capRemainingSeconds(at: now) {
                IntervalClock(seconds: left, caption: "left in the AMRAP", isCompact: isLandscapePhone)
            }
            if let progress = engine.intervalProgress {
                Text(Self.progressText(progress)).font(.headline).foregroundStyle(.secondary)
            }
            RestClock(remaining: engine.remainingSeconds(at: now) ?? 0, fraction: moment?.restFraction(at: now), isWalk: kind == .walk)
            HStack(spacing: DesignTokens.spaceMD) {
                Button("−15 s") { engine.adjustRest(by: -15, at: Date()) }
                    .buttonStyle(.bordered)
                Button("+15 s") { engine.adjustRest(by: 15, at: Date()) }
                    .buttonStyle(.bordered)
            }
            .disabled(engine.isPaused)
        }
        .frame(maxWidth: .infinity)
        let nextSide = VStack(spacing: DesignTokens.spaceMD) {
            Button {
                engine.skipRest(at: Date())
            } label: {
                Text("Start next set").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(engine.isPaused)

            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                Text("Up next").font(.caption).foregroundStyle(.secondary)
                opensExercise(exercise) {
                    Label {
                        Text(exerciseName(block.exerciseID)).font(.title3.weight(.semibold))
                    } icon: {
                        Image(systemName: exercise?.symbol ?? "figure.mixed.cardio").foregroundStyle(DesignTokens.accent)
                    }
                }
                .accessibilityAddTraits(.isHeader)
                if canChooseExercise {
                    Button("Choose another exercise", systemImage: "arrow.left.arrow.right") { show(.chooseExercise) }
                        .font(.subheadline)
                        .disabled(engine.isPaused)
                }
                Group {
                    if block.unlimitedRounds == true {
                        Text("Round \(next.set + 1)")
                    } else {
                        Text("Set \(next.set + 1) of \(block.sets.count)")
                    }
                    if inputs.reps == nil { Text(Self.describe(planned.target)) }
                    if exercise?.kind == .cardio, let effort = planned.targetRPE {
                        Text("Target RPE \(effort) out of 10")
                    }
                    if let zone = engine.plan.heartRateZone(at: next.block, library: library) {
                        Text("Zone \(zone)")
                    }
                    if let watts = block.activeWattTarget { Text("Target \(watts.text)") }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                SetInputSteppers(inputs: inputsBinding(next), units: units)
                if let suggestionReason {
                    Label(suggestionReason, systemImage: "wand.and.stars").font(.footnote).foregroundStyle(.secondary)
                }
                if let cue = exercise?.cues.first {
                    Text(cue).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .fmCard()
        }
        // The time left stays on screen while the next set is checked and changed.
        if usesSideBySide {
            // A phone turned sideways or an iPad: the rest clock on the left, what's next on the right.
            HStack(alignment: .center, spacing: DesignTokens.spaceLG) {
                scrollsIfTall { clockSide }
                scrollsIfTall { nextSide }.frame(maxWidth: 420)
            }
            .padding(.horizontal, DesignTokens.spaceMD)
            .padding(.vertical, isLandscapePhone ? DesignTokens.spaceXS : DesignTokens.spaceMD)
        } else if dynamicTypeSize.isAccessibilitySize {
            // With very large text everything scrolls, and the bar at the bottom keeps the time left in view.
            ScrollView {
                VStack(spacing: DesignTokens.spaceLG) {
                    clockSide
                    nextSide
                }
                .padding(DesignTokens.spaceMD)
            }
        } else {
            VStack(spacing: 0) {
                clockSide.padding(DesignTokens.spaceMD)
                ScrollView {
                    nextSide
                        .padding(.horizontal, DesignTokens.spaceMD)
                        .padding(.bottom, DesignTokens.spaceMD)
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    /// Wide enough for two columns: an iPad, or a phone turned sideways.
    private var usesSideBySide: Bool { horizontalSizeClass == .regular || verticalSizeClass == .compact }

    /// A phone held sideways, where height is short.
    private var isLandscapePhone: Bool { verticalSizeClass == .compact }

    // MARK: Water

    private var waterBanner: some View {
        HStack(spacing: DesignTokens.spaceSM) {
            Label("Water break: take a few sips.", systemImage: "drop.fill")
                .font(.headline)
                .foregroundStyle(DesignTokens.accent)
            Spacer()
            Button("Got it") { showingWater = false }
                .buttonStyle(.bordered)
        }
        .padding(DesignTokens.spaceMD)
        .background(.regularMaterial)
        .accessibilityElement(children: .combine)
    }

    /// Shows the water banner once per interval of workout time (pauses don't count).
    private func checkWaterReminder(at date: Date) {
        guard let minutes = (previewRequest == nil ? waterEveryMinutes : previewRequest?.waterEveryMinutes), minutes > 0, isRunning, !engine.isPaused else { return }
        let due = Int(engine.activeSeconds(at: date) / Double(minutes * 60))
        if due > waterRemindersShown {
            waterRemindersShown = due
            showingWater = true
            if coachOn { coach.say(.water, units: units) }
        }
    }

    // MARK: Watch taps

    /// EMOM, AMRAP and Tabata on the phone: a tap on the watch when work starts, at rest, on 3-2-1 and at the end.
    private func sendWatchTaps(at date: Date) {
        guard engine.plan.interval != nil, let heartRate else { return }
        for cue in tapTracker.cues(engine: engine, now: date) {
            if workoutHaptics, let kind = WatchTapRelay.kind(for: cue) {
                heartRate.sendToWatch([WatchTapRelay.key: kind.rawValue])
            }
        }
    }

    // MARK: Heart-rate target

    private func range(for zone: Int) -> HeartRateRange? {
        HeartRateRange(zone: zone, maxHeartRate: maxHeartRate)
            ?? (zone == engine.plan.targetZone ? zoneRange : nil)
    }

    private func addExerciseTime(_ seconds: Int) {
        let date = Date()
        engine.extendCurrentTimedSet(by: seconds, at: date)
        now = date
        updateLiveActivity(at: date)
    }

    private func updateLiveActivity(at date: Date) {
        liveActivity.update(engine: engine, heartRate: heartRate?.latestWorkoutSample,
                            targetRange: engine.activeHeartRateZone.flatMap { range(for: $0) }, now: date)
    }

    /// During the steady part: says, taps the phone and the watch when heart rate has drifted out of the zone,
    /// and says when it's back.
    private func checkZone(at date: Date) {
        guard let zone = engine.activeHeartRateZone, let range = range(for: zone), let heartRate else {
            zoneCoach = ZoneCoach()
            return
        }
        let nudge = zoneCoach.update(bpm: heartRate.bpm, range: range, now: date, active: heartRate.isRunning)
        guard let nudge else { return }
        if nudge != .backInZone {
            zoneNudges += 1
            if workoutHaptics, let kind = WatchTapRelay.kind(for: .zone(nudge)) {
                heartRate.sendToWatch([WatchTapRelay.key: kind.rawValue])
            }
        }
        if coachOn { coach.say(.zone(nudge), units: units) }
    }

    // MARK: Chrome

    private var isRunning: Bool {
        switch engine.phase {
        case .working, .resting: return true
        case .notStarted, .finished: return false
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if engine.isFinished {
                EmptyView()
            } else if isRunning {
                Button("End") { show(.end) }
            } else {
                Button("Cancel") { onClose(nil) }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if hasAirBike || currentEchoPairing != nil, !engine.isFinished {
                Button {
                    show(.bikeConnection)
                } label: {
                    Image(systemName: currentEchoPairing == nil ? "bicycle" : "antenna.radiowaves.left.and.right")
                        .foregroundStyle(bike.state == .connected ? DesignTokens.accent : Color.primary)
                }
                .accessibilityLabel(bike.state == .connected ? "Monitor connected" : "Connect Bluetooth monitor")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if isRunning, let block = engine.currentBlock {
                Button("Form") { if let exercise = library.exercise(id: block.exerciseID) { show(.exercise(exercise)) } }
                    .accessibilityLabel("Exercise form and demonstration")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if !engine.isFinished {
                Button {
                    coachOn.toggle()
                } label: {
                    Image(systemName: coachOn ? "speaker.wave.2.fill" : "speaker.slash")
                }
                .accessibilityLabel(coachOn ? "Turn off spoken coach" : "Turn on spoken coach")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if isRunning {
                Button {
                    if engine.isPaused {
                        if !waitingForEcho { engine.resume(at: Date()) }
                    } else { engine.pause(at: Date()) }
                } label: {
                    Image(systemName: engine.isPaused ? "play.fill" : "pause.fill")
                }
                .accessibilityLabel(engine.isPaused ? "Resume" : "Pause")
                .disabled(engine.waitingForEquipment == true)
            }
        }
    }

    private var progressBar: some View {
        VStack(spacing: isLandscapePhone ? DesignTokens.spaceXXS : DesignTokens.spaceXS) {
            if isLandscapePhone {
                // Sideways everything shares one row, so the bar takes as little of the short screen as it can.
                barProgress
                HStack(spacing: DesignTokens.spaceMD) {
                    barSetCount.font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    barStatus
                    barEndRounds
                    Spacer(minLength: 0)
                    barNext.font(.caption).foregroundStyle(.secondary)
                }
            } else {
                barStatus
                barProgress
                HStack {
                    barSetCount
                    Spacer()
                    barNext
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                barEndRounds
            }
        }
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.vertical, isLandscapePhone ? DesignTokens.spaceXXS : DesignTokens.spaceMD)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var barStatus: some View {
        if engine.waitingForEquipment == true {
            Text("Waiting for monitor").font(.subheadline.weight(.semibold)).foregroundStyle(DesignTokens.partial)
        } else if engine.isPaused {
            Text("Paused").font(.subheadline.weight(.semibold)).foregroundStyle(DesignTokens.partial)
        }
        if dynamicTypeSize.isAccessibilitySize, case .resting = engine.phase, let left = engine.remainingSeconds(at: now) {
            Label(Self.clock(left), systemImage: "timer")
                .font(.headline)
                .monospacedDigit()
                .accessibilityHidden(true)
        }
        if let heartRate { LiveHeartRateBadge(heartRate: heartRate) }
        if !isBenchmark, !engine.isPaused, case .working(let position, _) = engine.phase,
           let exercise = engine.currentBlock.flatMap({ library.exercise(id: $0.exerciseID) }),
           exercise.kind == .cardio {
            Menu {
                HeartRateZonePicker(zone: Binding(
                    get: { engine.plan.heartRateZone(at: position.block, library: library) },
                    set: { engine.selectHeartRateZone($0, forBlock: position.block, library: library) }
                ))
            } label: {
                if let zone = engine.plan.heartRateZone(at: position.block, library: library) {
                    if let range = range(for: zone), let heartRate {
                        ZoneTargetBadge(zone: zone, range: range, heartRate: heartRate)
                    } else {
                        Label("Zone \(zone)", systemImage: "heart")
                    }
                } else {
                    Label("Target heart-rate zone", systemImage: "heart")
                }
            }
            .accessibilityHint("Choose a target for this cardio exercise")
        }
    }

    @ViewBuilder
    private var barProgress: some View {
        if let cap = engine.plan.interval?.capSeconds {
            ProgressView(value: min(engine.activeSeconds(at: now), Double(cap)), total: Double(max(cap, 1)))
        } else if !engine.plan.hasUnlimitedRounds {
            ProgressView(value: Double(engine.finishedSetCount), total: Double(max(engine.plan.totalSets, 1)))
        }
    }

    @ViewBuilder
    private var barSetCount: some View {
        if let progress = engine.intervalProgress {
            Text(Self.progressText(progress))
        } else if engine.plan.hasUnlimitedRounds {
            Text("\(engine.log.filter { !$0.skipped }.count) sets completed")
        } else {
            Text("\(engine.finishedSetCount) of \(engine.plan.totalSets) sets")
        }
    }

    @ViewBuilder
    private var barNext: some View {
        if let next = engine.upNext {
            let block = engine.plan.blocks[next.block]
            Text("Next: \(exerciseName(block.exerciseID))")
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var barEndRounds: some View {
        if engine.isInUnlimitedRounds {
            Button("End rounds") { engine.finishRounds(at: Date()) }
                .buttonStyle(.bordered)
        }
    }

    // MARK: Actions

    private var gettingReady: some View {
        VStack(spacing: DesignTokens.spaceSM) {
            Text("Get ready").font(.title2.bold())
            BigNumber(text: leadInSeconds.formatted())
                .accessibilityLabel("\(leadInSeconds) seconds until the workout starts")
            if let first = engine.currentBlock {
                Text(exerciseName(first.exerciseID))
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(DesignTokens.spaceMD)
    }

    private func beginLeadIn() {
        guard case .notStarted = engine.phase else { return }
        if waitingForEcho {
            leadIn = nil
            show(.bikeConnection)
            return
        }
        leadIn = WorkoutLeadIn()
        leadInSeconds = WorkoutLeadIn.seconds
    }

    private func startWorkout() {
        guard !waitingForEcho else {
            show(.bikeConnection)
            return
        }
        let start = Date()
        engine.start(at: start)
        tickWorkout(at: start)
        now = start
        prepareInputs()
        if coachOn { coach.update(engine: engine, now: start, units: units) }
    }

    private func needsRepEntry(_ target: SetTarget) -> Bool {
        switch target {
        case .reps, .maxReps, .repsInTime: return true
        case .duration, .maxDuration: return false
        }
    }

    private func takesInputs(_ target: SetTarget, exercise: Exercise?) -> Bool {
        needsRepEntry(target) || exercise?.isWeighted == true
    }

    /// The reps and weight of a set that isn't done yet. A change goes to the engine, which is what gets logged,
    /// shown on the watch and kept if the app closes.
    private func inputsBinding(_ position: WorkoutPosition,
                               scope: WorkoutEngine.InputScope = .matchingSets) -> Binding<SetInputs> {
        Binding(get: {
            guard engine.plan.blocks.indices.contains(position.block),
                  engine.plan.blocks[position.block].sets.indices.contains(position.set) else { return SetInputs() }
            var inputs = engine.inputs(at: position, library: library)
            if inputs.reps == nil, case .working(position, _) = engine.phase,
               needsRepEntry(engine.target(at: position)) { inputs.reps = 0 }
            return inputs
        }, set: { new in
            let old = engine.inputs(at: position, library: library)
            engine.changeInputs(at: position, reps: new.reps == old.reps ? nil : new.reps,
                                weight: new.weight == old.weight ? nil : new.weight, scope: scope, library: library)
        })
    }

    /// The ready screen of a workout with weights: reps and weights to set before anything is timed.
    private var readySetup: WorkoutPreview.Setup? {
        guard !isBenchmark, engine.plan.usesWeights(library: library) else { return nil }
        return WorkoutPreview.Setup(
            engine: engine, units: units,
            suggestions: suggestions,
            inputs: { inputsBinding($0, scope: $1) })
    }

    private func primaryLabel(_ target: SetTarget) -> LocalizedStringKey {
        switch target {
        case .reps, .maxReps: return "Done set"
        case .repsInTime: return "Save reps"
        case .duration: return "End early"
        case .maxDuration: return "Stop"
        }
    }

    private func completeSet(target: SetTarget) {
        guard let position = engine.currentPosition else { return }
        let inputs = engine.inputs(at: position, library: library)
        var result = SetResult(weight: inputs.weight, rpe: rpe)
        if needsRepEntry(target) { result.reps = inputs.reps ?? 0 }
        engine.completeSet(result, at: Date())
    }

    private var watchWorkout: WatchPhoneWorkout? {
        guard let watchControls, let block = engine.currentBlock else { return nil }
        if case .notStarted = engine.phase, leadIn == nil {
            // The weights can be set from the wrist too, next to the rack.
            guard let setup = readySetup else { return nil }
            return WatchPhoneWorkout(exercise: exerciseName(block.exerciseID), workoutID: watchControls.workoutID,
                                     setup: .init(exercises: SetupExercise.list(setup.engine, library: library), canStart: canStart),
                                     units: units)
        }
        guard isRunning || leadIn != nil else { return nil }
        let inputs = engine.currentPosition.map { engine.inputs(at: $0, library: library) } ?? SetInputs()
        let command = WatchPhoneWorkout.Command.current(in: engine, workoutID: watchControls.workoutID)
        let score = liveWorkoutScore
        let distanceScore: LiveWorkoutScore?
        if case .distanceCardio? = score { distanceScore = score } else { distanceScore = nil }
        let strengthTimeScore: LiveWorkoutScore?
        if case .strengthTime? = score { strengthTimeScore = score } else { strengthTimeScore = nil }
        let working: Bool
        if case .working = engine.phase { working = true } else { working = false }
        return WatchPhoneWorkout(exercise: exerciseName(block.exerciseID),
                                 preparingSeconds: leadIn == nil ? nil : leadInSeconds,
                                 isPaused: engine.isPaused, command: command,
                                 reps: working && engine.currentSet.map({ needsRepEntry($0.target) }) == true ? inputs.reps ?? 0 : nil,
                                 weight: working ? inputs.weight.map { "\(Self.number($0)) \(units.weightUnit)" } : nil,
                                 liveScore: distanceScore == nil && strengthTimeScore == nil ? score : nil,
                                 repTempo: working && !engine.isPaused && repTempo?.position == engine.currentPosition ? repTempo : nil,
                                 distanceScore: distanceScore, strengthTimeScore: strengthTimeScore,
                                 workoutID: watchControls.workoutID, moment: WorkoutMoment(engine, library: library), units: units,
                                 // Interval workouts already send their own taps.
                                 tapsRest: workoutHaptics && engine.plan.interval == nil)
    }

    /// The ready screen's Start can be pressed.
    private var canStart: Bool {
        (previewRequest?.equipmentCanStart ?? initialEquipmentCanStart) && engine.plan.totalSets > 0
            && unavailableMinutes == nil && !waitingForEcho
    }

    private var watchHandlers: WatchConnector.PhoneWorkoutHandlers {
        .init(command: handleWatchCommand, change: handleWatchRequest, refresh: {
            tickWorkout(at: Date())
            updateWatch()
        })
    }

    private func updateWatch() {
        guard let watchControls else { return }
        watchControls.connector.updatePhoneWorkout(watchWorkout, id: watchControls.workoutID, handlers: watchHandlers)
    }

    private func handleWatchCommand(_ command: WatchPhoneWorkout.Command) -> Bool {
        guard let watchControls, command.workoutID == watchControls.workoutID, sheets.shown != .end else { return false }
        let date = Date()
        tickWorkout(at: date)
        guard command == WatchPhoneWorkout.Command.current(in: engine, workoutID: watchControls.workoutID) else { return false }
        if command.action == .skipRest {
            engine.skipRest(at: date)
        } else if let set = engine.currentSet {
            completeSet(target: set.target)
        }
        if engine.currentPosition != command.position { prepareInputs() }
        updateWatch()
        return true
    }

    /// Weights, reps, rest time and Start from the watch.
    private func handleWatchRequest(_ request: WatchPhoneWorkout.Request) -> Bool {
        guard let watchControls, request.workoutID == watchControls.workoutID, sheets.shown != .end else { return false }
        let date = Date()
        tickWorkout(at: date)
        let accepted: Bool
        if request.change == .start {
            guard case .notStarted = engine.phase, leadIn == nil, canStart else { return false }
            // The countdown needs the screen. With the iPhone locked, start right away.
            if isOnScreen { beginLeadIn() } else { startWorkout() }
            accepted = true
        } else {
            accepted = request.apply(to: &engine, at: date)
        }
        updateWatch()
        return accepted
    }

    private var isOnScreen: Bool {
        #if canImport(UIKit)
        UIApplication.shared.applicationState == .active
        #else
        true
        #endif
    }

    /// Works out what to lift in each exercise, from the plan, last time or the weight finder.
    private func prepareSuggestions() {
        var found: [String: ProgressionSuggestion] = [:]
        if !prefersSavedInputs {
            for block in engine.plan.blocks where found[block.exerciseID] == nil {
                guard let exercise = library.exercise(id: block.exerciseID) else { continue }
                found[block.exerciseID] = suggestion(for: exercise, plannedReps: block.sets.first?.target.prescribedReps)
            }
        }
        suggestions = found
        // A workout brought back after the app closed keeps the weights it started with.
        guard engine.startingWeights == nil else { return }
        var weights: [String: Double] = [:]
        for block in engine.plan.blocks where library.exercise(id: block.exerciseID)?.isWeighted == true {
            weights[block.exerciseID] = found[block.exerciseID]?.weight ?? units.fallbackWeight
        }
        engine.startingWeights = weights.isEmpty ? nil : weights
        engine.keepsPlannedWeights = prefersSavedInputs ? true : nil
    }

    private func suggestion(for exercise: Exercise, plannedReps: Int?) -> ProgressionSuggestion? {
        ProgressionSuggestion.make(
            exercise: exercise, lastSession: history(exercise.id), plannedReps: plannedReps,
            readiness: readiness, units: units, calibrated: workingWeights[exercise.id], feedback: historyFeedback(exercise.id))
    }

    /// Clears what was entered for the last set and says why this weight is suggested.
    private func prepareInputs() {
        guard let position = engine.currentPosition else { return }
        let block = engine.plan.blocks[position.block]
        rpe = nil
        suggestionReason = nil
        // Only on the first set of an exercise in this workout; later sets follow what you used.
        guard !engine.log.contains(where: { $0.exerciseID == block.exerciseID && !$0.skipped }),
              let suggestion = suggestions[block.exerciseID] else { return }
        if block.sets[position.set].weight == nil || suggestion.weight == nil { suggestionReason = suggestion.reason }
    }

    private func setIdleTimerDisabled(_ disabled: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #endif
    }

    /// "Superset · next: Dumbbell row" (or "rest after this" at the end of a round).
    private func supersetNote(_ position: WorkoutPosition) -> String? {
        guard engine.plan.blocks[position.block].supersetGroup != nil else { return nil }
        // An AMRAP circuit runs straight on, round after round.
        if engine.plan.interval?.format == .amrap, let next = engine.upNext {
            let name = library.exercise(id: engine.plan.blocks[next.block].exerciseID)?.name ?? ""
            return String(localized: "Next: \(name)")
        }
        if let next = engine.upNext, engine.plan.isSupersetContinuation(from: position, to: next) {
            let name = library.exercise(id: engine.plan.blocks[next.block].exerciseID)?.name ?? ""
            return "Superset · next: \(name)"
        }
        return "Superset · rest after this"
    }

    // MARK: Formatting

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// In a class station: "Round 2 of 3" (a floor station goes round its three moves; elsewhere each block is a round).
    private func stationProgress(_ position: WorkoutPosition) -> LocalizedStringKey? {
        let blocks = engine.plan.blocks
        guard let label = blocks[position.block].label else { return nil }
        let group = blocks.indices.filter { blocks[$0].label == label }
        guard let index = group.firstIndex(of: position.block) else { return nil }
        let moves = label.hasPrefix("Floor") ? max(Set(group.map { blocks[$0].exerciseID }).count, 1) : 1
        return "Round \(index / moves + 1) of \(max(group.count / moves, 1))"
    }

    /// "Minute 3 of 10", "Round 3 of 8", "Round 4".
    static func progressText(_ progress: IntervalProgress) -> LocalizedStringKey {
        switch progress {
        case .minute(let minute, let total): return "Minute \(minute) of \(total)"
        case .round(let round, let total): return "Round \(round) of \(total)"
        case .openRound(let round): return "Round \(round)"
        }
    }

    static func number(_ value: Double) -> String {
        SetInputs.number(value)
    }

    static func describe(_ target: SetTarget) -> String {
        switch target {
        case .reps(let count): return Plural.count(count, "rep")
        case .duration(let seconds): return clock(TimeInterval(seconds))
        case .maxReps: return "Max reps"
        case .maxDuration: return "Max hold"
        case .repsInTime(let seconds): return "Reps in \(clock(TimeInterval(seconds)))"
        }
    }
}

private extension SetTarget {
    var isRepsInTime: Bool {
        if case .repsInTime = self { return true }
        return false
    }
}

// MARK: - Pieces

struct BigNumber: View {
    let text: String
    var scale: CGFloat = 1
    /// Grows with Dynamic Type (shrinks to fit when it would overflow).
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 88
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        Text(text)
            // A little smaller on a phone turned sideways, where height is short.
            .font(.system(size: (verticalSizeClass == .compact ? size * 0.85 : size) * scale, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .contentTransition(.numericText())
    }
}

struct ExerciseHeader: View {
    let exercise: Exercise?
    let name: String
    let section: WorkoutSection
    let setNumber: Int
    let setCount: Int
    /// Interval workouts show "Minute 3 of 10" or "Round 4" instead of the set count.
    var progressText: LocalizedStringKey? = nil
    /// A class station ("Cardio 1", "Floor 2"), shown in place of the section.
    var station: String? = nil
    /// Two short lines, for where height is short.
    var isCompact = false

    var body: some View {
        if isCompact {
            VStack(spacing: 0) {
                Text(name)
                    .font(.title2.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                HStack(spacing: DesignTokens.spaceXS) {
                    if let station { Text(String(localized: String.LocalizationValue(station))) }
                    progress
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            }
        } else {
            VStack(spacing: DesignTokens.spaceXS) {
                Text((station.map { String(localized: String.LocalizationValue($0)) } ?? section.title).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Image(systemName: exercise?.symbol ?? "figure.mixed.cardio")
                    .font(.system(size: 44))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(DesignTokens.accent)
                    .accessibilityHidden(true)
                Text(name)
                    .font(DesignTokens.TypeStyle.hero)
                    .multilineTextAlignment(.center)
                progress
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var progress: Text {
        if let progressText { Text(progressText) } else { Text("Set \(setNumber) of \(setCount)") }
    }
}

/// The time left in an AMRAP, large enough to read from across the room.
struct IntervalClock: View {
    let seconds: TimeInterval
    let caption: LocalizedStringKey
    /// On one line, for where height is short.
    var isCompact = false

    var body: some View {
        let layout = isCompact ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: DesignTokens.spaceXS))
            : AnyLayout(VStackLayout(spacing: 0))
        layout {
            Text(ActiveWorkoutView.clock(seconds))
                .font(.system(isCompact ? .title2 : .largeTitle, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(seconds <= 10 ? DesignTokens.partial : DesignTokens.accent)
                .contentTransition(.numericText())
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension WorkoutSection {
    var title: String {
        switch self {
        case .warmUp: return String(localized: "Warm-up")
        case .main: return String(localized: "Workout")
        case .coolDown: return String(localized: "Cool-down")
        }
    }
}

/// Before starting: what's in the session.
struct WorkoutPreview: View {
    let plan: WorkoutPlan
    let library: ExerciseLibrary
    let equipment: Set<Equipment>
    var soreSpotChanges: [SoreSpotSwap.Change] = []
    var lowImpactChanges: [LowImpact.Change] = []
    var spinalLoadChanges: [EquipmentPrescription.Change] = []
    var equipmentLocations: [EquipmentLocation] = []
    var equipmentLocation: Binding<String>?
    var equipmentChanges: [EquipmentPrescription.Change] = []
    var equipmentCanStart = true
    var durationPicker: WorkoutDurationPicker?
    var movementFlags: MovementFlags = []
    var originalMovements: Binding<Bool>?
    /// For a workout with weights: what each set will be done with, to change before starting.
    var setup: Setup?
    let onStart: () -> Void

    struct Setup {
        let engine: WorkoutEngine
        let units: UnitSystem
        let suggestions: [String: ProgressionSuggestion]
        let inputs: (WorkoutPosition, WorkoutEngine.InputScope) -> Binding<SetInputs>
    }

    /// Weights come first: they are what the person opened this screen for.
    private var showsWeightsFirst: Bool { setup != nil && equipmentCanStart && plan.totalSets > 0 }

    var body: some View {
        List {
            if showsWeightsFirst {
                Section {
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Label("Get your weights ready", systemImage: "dumbbell.fill").font(.headline)
                        Text("Nothing is timed or logged until you press Start.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                exerciseSections
            }
            if let equipmentLocation {
                Section {
                    Picker("Equipment location", selection: equipmentLocation) {
                        ForEach(equipmentLocations) { location in
                            Text(location.displayName).tag(location.id)
                        }
                    }
                } footer: {
                    Text("This location applies to this workout only.")
                }
            }
            if let durationPicker { durationPicker }
            if let originalMovements {
                Section {
                    Toggle("Use original movements", isOn: originalMovements)
                        .labeledForMovement(movementFlags)
                } footer: {
                    Text("This choice applies to this workout.")
                }
            }
            if !equipmentChanges.isEmpty {
                Section("Equipment substitutions") {
                    ForEach(Array(equipmentChanges.enumerated()), id: \.offset) { _, change in
                        let original = library.exercise(id: change.from)?.name ?? change.from
                        ExerciseLink(exerciseID: change.from) {
                            if let replacement = change.to {
                                let substitute = library.exercise(id: replacement)?.name ?? replacement
                                Text("\(original) replaced with \(substitute) for the equipment at this location.")
                            } else {
                                Text("\(original) left out because its equipment is unavailable.")
                            }
                        }
                    }
                }
            }
            let missingEchoEquipment = RogueEchoMachine.allCases.filter { machine in
                !equipment.contains(machine.equipment) && plan.blocks.contains { $0.exerciseID == machine.exerciseID }
            }
            if !equipmentCanStart, !missingEchoEquipment.isEmpty {
                let names = ListFormatter.localizedString(byJoining: missingEchoEquipment.map(\.exerciseName))
                Text("This workout requires \(names). Choose a location with that equipment.")
            } else if !equipmentCanStart || plan.totalSets == 0 {
                Text("There are no eligible exercises for the main workout with these preferences and equipment.")
            }
            if !lowImpactChanges.isEmpty {
                LowImpactChangesSection(changes: lowImpactChanges, library: library)
            }
            if !spinalLoadChanges.isEmpty {
                SpinalLoadChangesSection(changes: spinalLoadChanges, library: library)
            }
            if !soreSpotChanges.isEmpty {
                SoreSpotChangesSection(changes: soreSpotChanges, library: library)
            }
            Section {
                if let interval = plan.interval {
                    LabeledContent("Format", value: String(localized: String.LocalizationValue(interval.format.subtitle)))
                }
                if !plan.hasUnlimitedRounds {
                    LabeledContent("Estimated time", value: "\(Int(ceil(WorkoutEstimate.seconds(for: plan) / 60))) min")
                    if plan.interval?.format != .amrap {
                        LabeledContent("Sets", value: "\(plan.totalSets)")
                    }
                }
            }
            Section { FuelingChecklist(timing: .before) }
            if !showsWeightsFirst { exerciseSections }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            Button(action: onStart) {
                Text("Start").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!equipmentCanStart || plan.totalSets == 0 || durationPicker?.unavailableMinutes != nil)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
    }

    @ViewBuilder
    private var exerciseSections: some View {
        let setups = setupExercises
        ForEach([WorkoutSection.warmUp, .main, .coolDown], id: \.self) { section in
            let indices = plan.blocks.indices.filter { plan.blocks[$0].section == section }
            if !indices.isEmpty {
                Section(section.title) {
                    ForEach(indices, id: \.self) { index in
                        let block = plan.blocks[index]
                        if block.supersetGroup != nil {
                            let range = plan.blockRange(containing: index)
                            if index == range.lowerBound || plan.blocks[index - 1].section != section {
                                Label(block.unlimitedRounds == true ? "Unlimited rounds" : "Superset",
                                      systemImage: "rectangle.stack")
                                    .font(.subheadline.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                                    .supersetRowBackground(start: true)
                            }
                            let isLast = index == range.upperBound - 1 || plan.blocks[index + 1].section != section
                            exerciseRow(at: index)
                                .supersetRowBackground(end: isLast && setups[index] == nil)
                            inputRows(setups[index])
                                .supersetRowBackground(end: false)
                        } else {
                            exerciseRow(at: index)
                            inputRows(setups[index])
                        }
                    }
                }
            }
        }
    }

    /// The exercises to set up, by block.
    private var setupExercises: [Int: SetupExercise] {
        guard showsWeightsFirst, let setup else { return [:] }
        return Dictionary(SetupExercise.list(setup.engine, library: library).map { ($0.position.block, $0) }) { first, _ in first }
    }

    @ViewBuilder
    private func inputRows(_ exercise: SetupExercise?) -> some View {
        if let setup, let exercise {
            // Why this weight, for as long as it is the suggested one.
            let suggestion = setup.suggestions[exercise.exerciseID]
            let isSuggested = suggestion?.weight != nil && suggestion?.weight == exercise.inputs.first?.weight
                && plan.blocks[exercise.position.block].sets.first?.weight == nil
            SetupInputRows(exercise: exercise, units: setup.units, reason: isSuggested ? suggestion?.reason : nil, inputs: setup.inputs)
        }
    }

    /// The block with the reps as they were changed, for its "3 × 8 reps" line.
    private func shownBlock(at index: Int) -> PlannedBlock {
        var block = plan.blocks[index]
        guard let engine = setup?.engine else { return block }
        for set in block.sets.indices { block.sets[set].target = engine.target(at: WorkoutPosition(block: index, set: set)) }
        return block
    }

    private func weightText(at index: Int) -> String? {
        guard let setup else { return nil }
        let weights = plan.blocks[index].sets.indices.compactMap {
            setup.engine.inputs(at: WorkoutPosition(block: index, set: $0), library: library).weight
        }
        guard let low = weights.min(), let high = weights.max() else { return nil }
        let range = low == high ? SetInputs.number(low) : "\(SetInputs.number(low))–\(SetInputs.number(high))"
        return "\(range) \(setup.units.weightUnit)"
    }

    private func exerciseRow(at index: Int) -> some View {
        let block = shownBlock(at: index)
        let exercise = library.exercise(id: block.exerciseID)
        return ExerciseLink(exerciseID: block.exerciseID) {
            Label {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text(exercise?.name ?? block.exerciseID)
                    Text([PlanText.sets(block, format: plan.interval?.format), weightText(at: index)]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let effort = PlanText.effort(block) {
                        Text(effort).font(.caption).foregroundStyle(.secondary)
                    }
                    if let zone = plan.heartRateZone(at: index, library: library) {
                        Text("Zone \(zone)").font(.caption).foregroundStyle(.secondary)
                    }
                    if let watts = block.activeWattTarget {
                        Text("Target \(watts.text)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: exercise?.symbol ?? "figure.mixed.cardio")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(DesignTokens.accent)
            }
        }
    }

}

enum PlanText {
    static func effort(_ block: PlannedBlock) -> String? {
        guard ExerciseLibrary.bundled.exercise(id: block.exerciseID)?.kind == .cardio else { return nil }
        let targets = block.sets.map(\.targetRPE)
        guard let first = targets.first, targets.contains(where: { $0 != nil }) else { return nil }
        if let first, targets.allSatisfy({ $0 == first }) {
            return String(localized: "Target RPE \(first) out of 10")
        }
        let sequence = ListFormatter.localizedString(byJoining: targets.map { $0?.formatted() ?? "–" })
        return String(localized: "Target RPE by set: \(sequence)")
    }

    /// "3 × 10 reps", "5 × 1:00 · walk 1:30", "Max reps".
    /// In an AMRAP each exercise is "15 reps a round"; EMOM sets say "every minute".
    static func sets(_ block: PlannedBlock, format: IntervalSpec.Format? = nil) -> String {
        guard let first = block.sets.first else { return "" }
        let target = ActiveWorkoutView.describe(first.target)
        if block.unlimitedRounds == true {
            return block.sets.allSatisfy { $0.target == first.target }
                ? String(localized: "\(target) a round")
                : String(localized: "Targets vary by round")
        }
        if format == .amrap { return String(localized: "\(target) a round") }
        let targets = block.sets.map(\.target)
        var text = targets.allSatisfy { $0 == first.target }
            ? (block.sets.count > 1 ? "\(block.sets.count) × \(target)" : target)
            : ListFormatter.localizedString(byJoining: targets.map(ActiveWorkoutView.describe))
        if first.windowSeconds != nil { text += " · " + String(localized: "every minute") }
        if first.recovery.kind == .walk, first.recovery.seconds > 0 {
            text += " · walk \(ActiveWorkoutView.clock(TimeInterval(first.recovery.seconds)))"
        }
        return text
    }
}

struct WorkoutSummaryView: View {
    let summary: WorkoutSummary
    let title: String
    let units: UnitSystem
    /// AMRAP result: full rounds and exercises into the next one.
    var amrap: (rounds: Int, extra: Int)? = nil
    /// XP, levels and badges earned in this workout.
    var celebration: Celebration? = nil
    var partialSession: ProgramSession?
    var feedbackWorkoutID: UUID?
    var reviewTargets: WorkoutTargetReviewButton?
    var indoorBikeSummary: FitnessMachineSummary?
    var indoorBikeName = "Air bike"
    var rogueMachineSummaries: [RogueEchoMachine: FitnessMachineSummary] = [:]
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.spaceLG) {
                Image(systemName: summary.endedEarly ? "checkmark.circle" : "checkmark.seal.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(DesignTokens.complete)
                    .symbolRenderingMode(.hierarchical)
                    .symbolEffect(.bounce, value: celebration != nil)
                    .accessibilityHidden(true)
                    .padding(.top, DesignTokens.spaceLG)
                Group {
                    if partialSession != nil { Text("Workout partially complete") }
                    else if summary.endedEarly { Text("Workout ended early") }
                    else { Text("Workout complete") }
                }
                .font(.title.weight(.bold))
                Text(title).foregroundStyle(.secondary)
                if let reviewTargets {
                    reviewTargets.padding(.horizontal, DesignTokens.spaceMD)
                }
                if let feedbackWorkoutID {
                    WorkoutFeedbackCheckIn(workoutID: feedbackWorkoutID)
                        .padding(.horizontal, DesignTokens.spaceMD)
                }
                if let celebration {
                    CelebrationCard(celebration: celebration)
                        .padding(.horizontal, DesignTokens.spaceMD)
                }
                VStack(spacing: DesignTokens.spaceSM) {
                    LabeledContent("Time", value: ActiveWorkoutView.clock(TimeInterval(summary.activeSeconds)))
                    if let amrap {
                        LabeledContent("Rounds", value: amrap.extra > 0 ? "\(amrap.rounds) + \(amrap.extra)" : "\(amrap.rounds)")
                    }
                    LabeledContent("Sets done", value: "\(summary.completedSets)")
                    if summary.skippedSets > 0 {
                        LabeledContent("Skipped", value: "\(summary.skippedSets)")
                    }
                    if summary.volume > 0 {
                        LabeledContent("Volume", value: "\(Int(summary.volume)) \(units.weightUnit)")
                    }
                }
                .fmCard()
                .padding(.horizontal, DesignTokens.spaceMD)
                if let indoorBikeSummary {
                    VStack(spacing: DesignTokens.spaceSM) {
                        Text(LocalizedStringKey(indoorBikeName)).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        FitnessMachineSummaryRows(summary: indoorBikeSummary, units: units)
                    }
                    .fmCard()
                    .padding(.horizontal, DesignTokens.spaceMD)
                }
                ForEach(RogueEchoMachine.allCases) { machine in
                    if let summary = rogueMachineSummaries[machine] {
                        VStack(spacing: DesignTokens.spaceSM) {
                            Text(LocalizedStringKey(machine.equipment.displayName))
                                .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                            FitnessMachineSummaryRows(summary: summary, units: units)
                        }
                        .fmCard()
                        .padding(.horizontal, DesignTokens.spaceMD)
                    }
                }
                FuelingChecklist(timing: .after)
                    .fmCard()
                    .padding(.horizontal, DesignTokens.spaceMD)
                if let partialSession {
                    RemainingProgramActions(session: partialSession)
                        .padding(.horizontal, DesignTokens.spaceMD)
                }
            }
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if let celebration, CelebrationCard.isBig(celebration) {
                ConfettiView().ignoresSafeArea()
            }
        }
        .sensoryFeedback(.success, trigger: celebration.map(CelebrationCard.isBig) ?? false)
        .safeAreaInset(edge: .bottom) {
            Button(action: onDone) {
                Text(partialSession == nil ? "Done" : "Leave for later")
                    .font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(DesignTokens.groupedBackground)
        }
    }
}
