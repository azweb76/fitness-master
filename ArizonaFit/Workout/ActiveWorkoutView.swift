import SwiftUI
import Combine
#if canImport(UIKit)
import UIKit
#endif

/// Full-screen guided workout: one exercise, one big number, one primary action.
struct ActiveWorkoutView: View {
    let library: ExerciseLibrary
    let units: UnitSystem
    /// Last logged sets for an exercise, for prefilling reps and weight.
    let history: (String) -> [LoggedSet]
    private let historyFeedback: (String) -> WorkoutFeedback?
    private let feedbackWorkoutID: UUID?
    /// Called with the finished engine after the summary, or nil when discarded.
    let onClose: (WorkoutEngine?) -> Void

    @State private var engine: WorkoutEngine
    @State private var now = Date()
    @State private var reps = 0
    @State private var weight: Double = 0
    @State private var rpe: Int?
    @State private var confirmEnd = false
    @State private var liveActivity = WorkoutLiveActivity()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    @State private var infoExercise: Exercise?
    /// True once the stepper changed reps in this set: the watch's count stops overwriting it.
    @State private var repsAdjusted = false
    /// Why the weight or reps were suggested ("+5 lb: you hit every set last time").
    @State private var suggestionReason: String?
    /// Today's readiness, for smart progression (nil without Health data).
    private let readiness: Readiness.Level?
    private let workingWeights: [String: Double]
    private let prefersSavedInputs: Bool
    /// Live heart rate from the watch or a Bluetooth strap (nil in the benchmark).
    private let heartRate: LiveHeartRate?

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
    /// Zone 2: the heart rates to stay between, and when to nudge.
    private let zoneRange: HeartRateRange?
    @State private var zoneCoach = ZoneCoach()
    @State private var zoneNudges = 0
    private let checkpoint: ((WorkoutEngine, Date) -> String?)?
    private let saveFinished: ((WorkoutEngine) -> WorkoutSaveResult)?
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
    @State private var confirmDiscardAfterFailure = false
    private let timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    init(plan: WorkoutPlan,
         initialEngine: WorkoutEngine? = nil,
         library: ExerciseLibrary = .bundled,
         units: UnitSystem,
         startImmediately: Bool = false,
         heartRate: LiveHeartRate? = nil,
         readiness: Readiness.Level? = nil,
         history: @escaping (String) -> [LoggedSet] = { _ in [] },
         historyFeedback: @escaping (String) -> WorkoutFeedback? = { _ in nil },
         feedbackWorkoutID: UUID? = nil,
         workingWeights: [String: Double] = [:],
         prefersSavedInputs: Bool = false,
         waterEveryMinutes: Int? = nil,
         equipmentLocations: [EquipmentLocation] = [],
         equipmentLocationID: String? = nil,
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
         initialUnavailableDuration: Int? = nil,
         initialDuration: WorkoutDurationSelection? = nil,
         isChallenge: Bool = false,
         selectDuration: ((Int?) -> ActiveWorkoutRequest?)? = nil,
         durationFallback: ((Int) -> DailyCoach.Routine?)? = nil,
         startDurationFallback: ((DailyCoach.Routine) -> Void)? = nil,
         checkpoint: ((WorkoutEngine, Date) -> String?)? = nil,
         saveFinished: ((WorkoutEngine) -> WorkoutSaveResult)? = nil,
         remainingSession: (() -> ProgramSession?)? = nil,
         onClose: @escaping (WorkoutEngine?) -> Void) {
        self.checkpoint = checkpoint
        self.saveFinished = saveFinished
        self.remainingSession = remainingSession
        self.zoneRange = zoneRange
        self.equipmentLocations = equipmentLocations
        initialEquipmentLocationID = equipmentLocationID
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
        self.readiness = readiness
        self.library = library
        self.units = units
        self.history = history
        self.historyFeedback = historyFeedback
        self.feedbackWorkoutID = feedbackWorkoutID
        self.onClose = onClose
        _engine = State(initialValue: initialEngine ?? WorkoutEngine(plan: plan))
    }

    var body: some View {
        NavigationStack {
            Group {
                switch engine.phase {
                case .notStarted:
                    WorkoutPreview(plan: engine.plan, library: library,
                                   soreSpotChanges: previewRequest?.soreSpotChanges ?? soreSpotChanges,
                                   lowImpactChanges: previewRequest?.lowImpactChanges ?? lowImpactChanges,
                                   spinalLoadChanges: previewRequest?.spinalLoadChanges ?? spinalLoadChanges,
                                   equipmentLocations: equipmentLocations,
                                   equipmentLocation: equipmentLocationBinding,
                                   equipmentChanges: previewRequest?.equipmentChanges ?? initialEquipmentChanges,
                                   equipmentCanStart: previewRequest?.equipmentCanStart ?? initialEquipmentCanStart,
                                   durationPicker: durationPicker,
                                   movementFlags: movementFlags, originalMovements: originalMovementsBinding) {
                        let start = Date()
                        engine.start(at: start)
                        now = start
                        prepareInputs()
                    }
                case .working(let position, _):
                    workingView(position)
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
            now = date
            engine.tick(now: date)
            liveActivity.update(engine: engine, heartRate: heartRate?.bpm, now: date)
            checkWaterReminder(at: date)
            if isRunning, date.timeIntervalSince(lastCheckpointAt) >= 15 { writeCheckpoint(at: date) }
            sendWatchTaps(at: date)
            checkZone(at: date)
            if coachOn {
                coach.update(engine: engine, now: date, countedReps: heartRate?.watchReps, units: units)
            }
        }
        .onChange(of: coachOn) { _, on in
            if !on { coach.stop() }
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
        .onChange(of: engine, initial: true) { _, current in
            if current.isFinished { finishIfNeeded() }
            else { writeCheckpoint(at: Date()) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { writeCheckpoint(at: Date()) }
        }
        .onReceive(NotificationCenter.default.publisher(for: WorkoutCommand.notification)) { note in
            guard let raw = note.userInfo?["command"] as? String, let command = WorkoutCommand(rawValue: raw) else { return }
            let at = Date()
            switch command {
            case .skipRest: engine.skipRest(at: at)
            case .addRest: engine.adjustRest(by: 30, at: at)
            case .pause: engine.pause(at: at)
            case .resume: engine.resume(at: at)
            }
            liveActivity.update(engine: engine, heartRate: heartRate?.bpm, now: at)
        }
        .onChange(of: countingKey) { _, key in updateWatchCounting(key) }
        .onReceive(heartRate?.$watchReps.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { counted in
            if let counted, counted > 0, !repsAdjusted { reps = counted }
        }
        .sensoryFeedback(.success, trigger: engine.finishedSetCount) { _, _ in workoutHaptics }
        .confirmationDialog("End workout?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End and save") { engine.end(at: Date()) }
            Button("Discard workout", role: .destructive) { onClose(nil) }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("Sets you've finished are saved. Discarding throws this workout away.")
        }
        .confirmationDialog("Discard unsaved workout?", isPresented: $confirmDiscardAfterFailure, titleVisibility: .visible) {
            Button("Discard workout", role: .destructive) { onClose(nil) }
        } message: {
            Text("Your completed sets will be removed from this saved session.")
        }
        .onAppear {
            setIdleTimerDisabled(true)
            if startImmediately, case .notStarted = engine.phase {
                let start = Date()
                engine.start(at: start)
                now = start
            }
            if isRunning { prepareInputs() }
        }
        .onDisappear {
            setIdleTimerDisabled(false)
            liveActivity.end()
            coach.stop()
        }
        .interactiveDismissDisabled()
        .sheet(item: $infoExercise) { ExerciseDetailSheet(exercise: $0, workoutStatus: formWorkoutStatus) }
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
        engine = WorkoutEngine(plan: request.plan)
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

    private func writeCheckpoint(at date: Date) {
        guard isRunning, let checkpoint else { return }
        lastCheckpointAt = date
        checkpointError = checkpoint(engine, date)
    }

    private func finishIfNeeded() {
        guard completion == nil, let saveFinished else { return }
        completion = saveFinished(engine)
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
                                   partialSession: remainingSession?(), feedbackWorkoutID: feedbackWorkoutID) {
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
                        Button("Retry save") { completion = saveFinished?(engine) }.buttonStyle(.borderedProminent)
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
        let block = engine.plan.blocks[position.block]
        let planned = block.sets[position.set]
        let exercise = library.exercise(id: block.exerciseID)
        let header = VStack(spacing: DesignTokens.spaceLG) {
            if let left = engine.capRemainingSeconds(at: now) {
                IntervalClock(seconds: left, caption: "left in the AMRAP")
            }
            ExerciseHeader(exercise: exercise, fallbackName: block.exerciseID, section: block.section,
                           setNumber: position.set + 1, setCount: block.sets.count,
                           progressText: engine.intervalProgress.map(Self.progressText) ?? stationProgress(position),
                           station: block.label)
            if let note = supersetNote(position) {
                Label(note, systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DesignTokens.accent)
            }
            targetDisplay(planned.target)
            if let targetRPE = planned.targetRPE {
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
        let controls = VStack(spacing: DesignTokens.spaceLG) {
            if needsRepEntry(planned.target) {
                repEntry(exercise: exercise)
            }
            if isBenchmark, BenchmarkTest.runWalk12.matches(exerciseID: block.exerciseID, target: planned.target) {
                Text(block.exerciseID == ExerciseLibrary.ID.briskWalk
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
            VStack(spacing: DesignTokens.spaceSM) {
                Button {
                    completeSet(exercise: exercise, target: planned.target)
                } label: {
                    Text(primaryLabel(planned.target))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(engine.isPaused)

                HStack {
                    Button("Skip set") { engine.skipSet(at: Date()) }
                    Spacer()
                    if engine.plan.interval?.format != .amrap {
                        Button(engine.isInSuperset ? "Add a round" : "Add a set", systemImage: "plus.circle") {
                            engine.addRound()
                        }
                    }
                }
                .disabled(engine.isPaused)
            }
            .padding(.horizontal, DesignTokens.spaceMD)
        }
        ScrollView {
            if horizontalSizeClass == .regular {
                // iPad / large landscape: big number on the left, logging on the right.
                HStack(alignment: .center, spacing: DesignTokens.spaceXL) {
                    header.frame(maxWidth: .infinity)
                    controls.frame(maxWidth: 420)
                }
                .padding(DesignTokens.spaceXL)
            } else {
                VStack(spacing: DesignTokens.spaceLG) {
                    header
                    controls
                }
                .padding(DesignTokens.spaceMD)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func targetDisplay(_ target: SetTarget) -> some View {
        VStack(spacing: DesignTokens.spaceXXS) {
            switch target {
            case .reps(let count):
                BigNumber(text: "\(count)")
                Text("reps").font(.title3).foregroundStyle(.secondary)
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

    @ViewBuilder
    private func repEntry(exercise: Exercise?) -> some View {
        VStack(spacing: DesignTokens.spaceSM) {
            Stepper(value: stepperReps, in: 0...500) {
                LabeledContent("Reps done", value: "\(reps)")
            }
            if let heartRate { WatchRepCountNote(heartRate: heartRate, adjusted: repsAdjusted) }
            if exercise?.isWeighted == true {
                Stepper(value: $weight, in: 0...1000, step: units.weightIncrement) {
                    LabeledContent("Weight", value: "\(Self.number(weight)) \(units.weightUnit)")
                }
            }
            if let suggestionReason {
                Label(suggestionReason, systemImage: "wand.and.stars")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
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
        .fmCard()
    }

    // MARK: Resting

    @ViewBuilder
    private func restingView(next: WorkoutPosition, kind: Recovery.Kind) -> some View {
        let block = engine.plan.blocks[next.block]
        let exercise = library.exercise(id: block.exerciseID)
        VStack(spacing: DesignTokens.spaceLG) {
            Spacer(minLength: DesignTokens.spaceMD)
            if let left = engine.capRemainingSeconds(at: now) {
                IntervalClock(seconds: left, caption: "left in the AMRAP")
            }
            if let progress = engine.intervalProgress {
                Text(Self.progressText(progress)).font(.headline).foregroundStyle(.secondary)
            }
            Label(kind == .walk ? "Walk" : "Rest", systemImage: kind == .walk ? "figure.walk" : "pause.circle")
                .font(.title2.weight(.semibold))
                .symbolRenderingMode(.hierarchical)
            BigNumber(text: Self.clock(engine.remainingSeconds(at: now) ?? 0))
            HStack(spacing: DesignTokens.spaceMD) {
                Button("−15 s") { engine.adjustRest(by: -15, at: Date()) }
                    .buttonStyle(.bordered)
                Button("+15 s") { engine.adjustRest(by: 15, at: Date()) }
                    .buttonStyle(.bordered)
            }
            .disabled(engine.isPaused)
            Button {
                engine.skipRest(at: Date())
            } label: {
                Text("Start next set").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(engine.isPaused)
            .padding(.horizontal, DesignTokens.spaceMD)

            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text("Up next").font(.caption).foregroundStyle(.secondary)
                Label("\(exercise?.name ?? block.exerciseID) · set \(next.set + 1) of \(block.sets.count)",
                      systemImage: exercise?.symbol ?? "figure.mixed.cardio")
                Text(Self.describe(block.sets[next.set].target)).font(.subheadline).foregroundStyle(.secondary)
            }
            .fmCard()
            .padding(.horizontal, DesignTokens.spaceMD)
            Spacer()
        }
        .padding(DesignTokens.spaceMD)
    }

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

    // MARK: Zone 2

    /// During the steady part: says, taps the phone and the watch when heart rate has drifted out of the zone,
    /// and says when it's back.
    private func checkZone(at date: Date) {
        guard let zoneRange, let heartRate else { return }
        let nudge = zoneCoach.update(bpm: heartRate.bpm, range: zoneRange, now: date, active: ZoneTwo.isSteady(engine))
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
                Button("End") { confirmEnd = true }
            } else {
                Button("Cancel") { onClose(nil) }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if isRunning, let block = engine.currentBlock {
                Button("Form") { infoExercise = library.exercise(id: block.exerciseID) }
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
                    if engine.isPaused { engine.resume(at: Date()) } else { engine.pause(at: Date()) }
                } label: {
                    Image(systemName: engine.isPaused ? "play.fill" : "pause.fill")
                }
                .accessibilityLabel(engine.isPaused ? "Resume" : "Pause")
            }
        }
    }

    private var progressBar: some View {
        VStack(spacing: DesignTokens.spaceXS) {
            if engine.isPaused {
                Text("Paused").font(.subheadline.weight(.semibold)).foregroundStyle(DesignTokens.partial)
            }
            if let heartRate { LiveHeartRateBadge(heartRate: heartRate) }
            if let zoneRange, let heartRate, ZoneTwo.isSteady(engine) {
                ZoneTargetBadge(range: zoneRange, heartRate: heartRate)
            }
            if let cap = engine.plan.interval?.capSeconds {
                ProgressView(value: min(engine.activeSeconds(at: now), Double(cap)), total: Double(max(cap, 1)))
            } else {
                ProgressView(value: Double(engine.finishedSetCount), total: Double(max(engine.plan.totalSets, 1)))
            }
            HStack {
                if let progress = engine.intervalProgress {
                    Text(Self.progressText(progress))
                } else {
                    Text("\(engine.finishedSetCount) of \(engine.plan.totalSets) sets")
                }
                Spacer()
                if let next = engine.upNext {
                    let block = engine.plan.blocks[next.block]
                    Text("Next: \(library.exercise(id: block.exerciseID)?.name ?? block.exerciseID)")
                        .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(DesignTokens.spaceMD)
        .background(.regularMaterial)
    }

    // MARK: Actions

    private func needsRepEntry(_ target: SetTarget) -> Bool {
        switch target {
        case .reps, .maxReps, .repsInTime: return true
        case .duration, .maxDuration: return false
        }
    }

    private func primaryLabel(_ target: SetTarget) -> LocalizedStringKey {
        switch target {
        case .reps, .maxReps: return "Done set"
        case .repsInTime: return "Save reps"
        case .duration: return "End early"
        case .maxDuration: return "Stop"
        }
    }

    /// The stepper's binding: any change means the person is setting the count themselves.
    private var stepperReps: Binding<Int> {
        Binding(get: { reps }, set: { value in
            if value != reps { repsAdjusted = true }
            reps = value
        })
    }

    /// The rep set being worked on right now (nil while resting, paused or timing).
    private var countingKey: String? {
        guard !engine.isPaused, case .working(let position, _) = engine.phase else { return nil }
        let block = engine.plan.blocks[position.block]
        guard needsRepEntry(block.sets[position.set].target) else { return nil }
        return "\(position.block).\(position.set).\(block.exerciseID)"
    }

    /// Asks the watch to count this set's reps (when Apple Watch is the heart-rate source).
    private func updateWatchCounting(_ key: String?) {
        guard let heartRate else { return }
        repsAdjusted = false
        guard let key, let exerciseID = key.split(separator: ".", maxSplits: 2).last.map(String.init) else {
            heartRate.endRepSet()
            return
        }
        heartRate.beginRepSet(exerciseID: exerciseID)
        if heartRate.watchReps != nil { reps = 0 }   // counts up live
    }

    private func completeSet(exercise: Exercise?, target: SetTarget) {
        // Nothing counted and nothing entered: fall back to the target, as without counting.
        if heartRate?.watchReps == 0, !repsAdjusted, case .reps(let planned) = target { reps = planned }
        let counted = heartRate?.watchReps ?? 0
        let times = heartRate?.watchRepTimes ?? []
        let speeds = heartRate?.watchRepSpeeds ?? []
        heartRate?.endRepSet()
        var result = SetResult(rpe: rpe)
        if counted > 0, counted == reps, times.count == counted {
            result.repTimes = times
            if speeds.count == counted { result.repSpeeds = speeds }
        }
        if heartRate?.countRepsWithWatch == true, counted > 0 || repsAdjusted, let block = engine.currentBlock {
            DiagnosticLog.shared.record("set \(block.exerciseID): watch counted \(counted), saved \(reps)\(repsAdjusted ? " (adjusted)" : "")")
        }
        if needsRepEntry(target) { result.reps = reps }
        if exercise?.isWeighted == true { result.weight = weight }
        engine.completeSet(result, at: Date())
    }

    /// Prefills reps from the target and weight from the plan or last time (with progression).
    private func prepareInputs() {
        guard let position = engine.currentPosition else { return }
        let block = engine.plan.blocks[position.block]
        let planned = block.sets[position.set]
        var plannedReps: Int?
        switch planned.target {
        case .reps(let count):
            reps = count
            plannedReps = count
        default: reps = 0
        }
        rpe = nil
        suggestionReason = nil
        // Smart progression only on the first set of an exercise in this workout; later sets follow what you used.
        let earlierToday = engine.log.last(where: { $0.exerciseID == block.exerciseID && !$0.skipped })
        let suggestion = earlierToday == nil && !prefersSavedInputs
            ? library.exercise(id: block.exerciseID).map {
                ProgressionSuggestion.make(exercise: $0, lastSession: history(block.exerciseID), plannedReps: plannedReps,
                                           readiness: readiness, units: units,
                                           calibrated: workingWeights[block.exerciseID], feedback: historyFeedback(block.exerciseID))
            }
            : nil
        if let suggestedReps = suggestion?.reps {
            reps = suggestedReps
        }
        if prefersSavedInputs, let saved = planned.weight {
            weight = saved
        } else if let earlier = earlierToday, let used = earlier.result?.weight {
            weight = used
        } else if let suggested = planned.weight {
            weight = suggested
        } else if let next = suggestion?.weight {
            weight = next
        } else {
            weight = units == .imperial ? 15 : 7.5
        }
        if planned.weight == nil || suggestion?.weight == nil { suggestionReason = suggestion?.reason }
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
        value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.1f", value)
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
    /// Grows with Dynamic Type (shrinks to fit when it would overflow).
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 88

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .contentTransition(.numericText())
    }
}

struct ExerciseHeader: View {
    let exercise: Exercise?
    let fallbackName: String
    let section: WorkoutSection
    let setNumber: Int
    let setCount: Int
    /// Interval workouts show "Minute 3 of 10" or "Round 4" instead of the set count.
    var progressText: LocalizedStringKey? = nil
    /// A class station ("Cardio 1", "Floor 2"), shown in place of the section.
    var station: String? = nil

    var body: some View {
        VStack(spacing: DesignTokens.spaceXS) {
            Text((station.map { String(localized: String.LocalizationValue($0)) } ?? section.title).uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Image(systemName: exercise?.symbol ?? "figure.mixed.cardio")
                .font(.system(size: 44))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(DesignTokens.accent)
                .accessibilityHidden(true)
            Text(exercise?.name ?? fallbackName)
                .font(DesignTokens.TypeStyle.hero)
                .multilineTextAlignment(.center)
            Group {
                if let progressText {
                    Text(progressText)
                } else {
                    Text("Set \(setNumber) of \(setCount)")
                }
            }
            .font(.headline)
            .foregroundStyle(.secondary)
        }
    }
}

/// The time left in an AMRAP, large enough to read from across the room.
struct IntervalClock: View {
    let seconds: TimeInterval
    let caption: LocalizedStringKey

    var body: some View {
        VStack(spacing: 0) {
            Text(ActiveWorkoutView.clock(seconds))
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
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
    let onStart: () -> Void

    var body: some View {
        List {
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
                        if let replacement = change.to {
                            let substitute = library.exercise(id: replacement)?.name ?? replacement
                            Text("\(original) replaced with \(substitute) for the equipment at this location.")
                        } else {
                            Text("\(original) left out because its equipment is unavailable.")
                        }
                    }
                }
            }
            if !equipmentCanStart || plan.totalSets == 0 {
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
                LabeledContent("Estimated time", value: "\(Int(ceil(WorkoutEstimate.seconds(for: plan) / 60))) min")
                if plan.interval?.format != .amrap {
                    LabeledContent("Sets", value: "\(plan.totalSets)")
                }
            }
            Section { FuelingChecklist(timing: .before) }
            ForEach([WorkoutSection.warmUp, .main, .coolDown], id: \.self) { section in
                let blocks = plan.blocks.filter { $0.section == section }
                if !blocks.isEmpty {
                    Section(section.title) {
                        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                            exerciseRow(block)
                        }
                    }
                }
            }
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

    private func exerciseRow(_ block: PlannedBlock) -> some View {
        let exercise = library.exercise(id: block.exerciseID)
        return ExerciseLink(exerciseID: block.exerciseID) {
            Label {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text(exercise?.name ?? block.exerciseID)
                    Text(PlanText.sets(block, format: plan.interval?.format))
                        .font(.caption).foregroundStyle(.secondary)
                    if let effort = PlanText.effort(block) {
                        Text(effort).font(.caption).foregroundStyle(.secondary)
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
    /// XP, level, badges and trek progress this workout earned.
    var celebration: Celebration? = nil
    var partialSession: ProgramSession?
    var feedbackWorkoutID: UUID?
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

/// Under the reps stepper while the watch counts: "Apple Watch is counting".
struct WatchRepCountNote: View {
    @ObservedObject var heartRate: LiveHeartRate
    let adjusted: Bool

    var body: some View {
        if heartRate.watchReps != nil {
            Label(adjusted ? "Your count (Apple Watch counting paused)" : "Apple Watch is counting · adjust if it's off",
                  systemImage: "applewatch.radiowaves.left.and.right")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
