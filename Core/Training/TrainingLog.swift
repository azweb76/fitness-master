import Foundation

/// Read-only questions about training history. Pure; pass a Calendar to fix the time zone in tests.
/// Workouts from other apps (Apple Workout app, Watch) count toward minutes, goal days and the streak;
/// An explicitly linked import can also complete a program session without duplicating training time.
struct TrainingLog: Sendable {
    let workouts: [CompletedWorkout]
    let external: [ExternalWorkout]
    let importedCredits: [UUID: ImportedSessionCredit]
    var calendar: Calendar = .current
    let units: UnitSystem?

    init(workouts: [CompletedWorkout], external: [ExternalWorkout] = [],
         importedCredits: [UUID: ImportedSessionCredit] = [:], calendar: Calendar = .current, units: UnitSystem? = nil) {
        self.workouts = workouts.sorted { $0.date < $1.date }
        self.external = external.sorted { $0.startDate < $1.startDate }
        self.importedCredits = importedCredits
        self.calendar = calendar
        self.units = units
    }

    /// Every workout from both sources, newest first.
    var history: [HistoryEntry] {
        (workouts.map(HistoryEntry.app) + external.map(HistoryEntry.health)).sorted { $0.date > $1.date }
    }

    /// (start, minutes) for every workout that counts toward time goals.
    private var timedEntries: [(date: Date, minutes: Double)] {
        workouts.map { ($0.date, $0.minutes) } + external.map { ($0.startDate, $0.minutes) }
    }

    // MARK: Minutes and goal days

    func minutes(on day: Date) -> Double {
        timedEntries.filter { calendar.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.minutes }
    }

    func workoutCount(on day: Date) -> Int {
        timedEntries.filter { calendar.isDate($0.date, inSameDayAs: day) }.count
    }

    func goalMet(on day: Date, goalMinutes: Int) -> Bool {
        minutes(on: day) >= Double(goalMinutes)
    }

    /// Days where trained minutes reached the goal.
    func goalDays(goalMinutes: Int) -> [Date] {
        var dailyMinutes: [Date: Double] = [:]
        for entry in timedEntries {
            dailyMinutes[calendar.startOfDay(for: entry.date), default: 0] += entry.minutes
        }
        return dailyMinutes.keys.filter { dailyMinutes[$0, default: 0] >= Double(goalMinutes) }.sorted()
    }

    /// Days with at least one workout from any source (ArizonaFit, Workout app, Watch, …), any length.
    var workoutDays: [Date] {
        Set(timedEntries.map { calendar.startOfDay(for: $0.date) }).sorted()
    }

    /// Workout days in a row, from any source and of any length, allowing one rest day between them
    /// (programs train 3–6 days a week). Alive while the last workout day is today, yesterday or the day before.
    /// Streak shields cover extra missed days (see `streakStatus(now:)`).
    func streak(now: Date) -> Int {
        streakStatus(now: now).days
    }

    func goalDaysThisMonth(goalMinutes: Int, now: Date) -> Int {
        goalDays(goalMinutes: goalMinutes).filter { calendar.isDate($0, equalTo: now, toGranularity: .month) }.count
    }

    struct WeekTotal: Hashable, Identifiable, Sendable {
        var weekStart: Date
        var minutes: Double
        var id: Date { weekStart }
    }

    /// Minutes per week for the last `weeks` weeks, oldest first.
    func weeklyMinutes(weeks: Int, now: Date) -> [WeekTotal] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        return (0..<max(weeks, 0)).reversed().compactMap { offset in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek),
                  let interval = calendar.dateInterval(of: .weekOfYear, for: start) else { return nil }
            let minutes = timedEntries.filter { interval.contains($0.date) }.reduce(0) { $0 + $1.minutes }
            return WeekTotal(weekStart: start, minutes: minutes)
        }
    }

    func dayGap(from earlier: Date, to later: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: earlier), to: calendar.startOfDay(for: later)).day ?? .max
    }

    // MARK: Program position

    var completedSessionIDs: Set<UUID> { completedSessionIDs(before: .distantFuture) }

    func completedSessionIDs(before end: Date) -> Set<UUID> {
        let attempts = Dictionary(grouping: workouts.filter { $0.programSessionID != nil && $0.date < end }, by: \.programSessionID)
        let imported = importedCredits.values.filter { $0.completedAt < end }.map(\.sessionID)
        return Set(attempts.compactMap { id, attempts in
            status(of: attempts, before: end).isComplete ? id : nil
        }).union(imported)
    }

    func programStatus(for id: UUID) -> ProgramSessionStatus {
        if importedCredits.values.contains(where: { $0.sessionID == id }) { return .completed }
        return status(of: workouts.filter { $0.programSessionID == id }, before: .distantFuture)
    }

    func prescription(for session: ProgramSession) -> ProgramPrescription {
        let attempts = workouts.filter { $0.programSessionID == session.id }
        let completed = programStatus(for: session.id).isComplete
        let positions = Set(attempts.compactMap(\.programCredit).flatMap(\.creditedPositions))
        var plan = session.plan
        // Generated strength sessions start with jumping jacks, except the return-to-exercise walk.
        if session.kind == .strengthA || session.kind == .strengthB,
           plan.title.hasPrefix("\(session.kind.title) · Week "),
           let first = plan.blocks.first, first.section == .warmUp,
           first.exerciseID == LowImpact.stepJacks, first.movementSourceID == nil {
            plan.blocks[0].movementSourceID = "jumping-jacks"
        }
        // Older Run / Walk blocks used the walk ID for their already-adapted main running intervals.
        if session.kind == .cardio, session.customAssignmentID == nil {
            for index in plan.blocks.indices where plan.blocks[index].section == .main
                && plan.blocks[index].exerciseID == ExerciseLibrary.ID.briskWalk && plan.blocks[index].movementSourceID == nil {
                plan.blocks[index].movementSourceID = ExerciseLibrary.ID.easyRun
            }
            if plan.blocks.contains(where: { $0.section == .main && $0.movementSourceID == ExerciseLibrary.ID.easyRun }) {
                plan.title = SessionKind.cardio.title
            }
        }
        return ProgramPrescription(plan: plan, alreadyDone: completed ? [] : positions)
    }

    private func status(of attempts: [CompletedWorkout], before end: Date) -> ProgramSessionStatus {
        guard !attempts.isEmpty else { return .pending }
        if attempts.contains(where: { $0.programCredit == nil }) { return .completed }
        let credit = attempts.compactMap(\.programCredit)
        if credit.contains(where: { $0.markedCompleteAt.map { $0 < end } == true }) { return .markedComplete }
        let positions = Set(credit.flatMap(\.creditedPositions))
        guard let required = credit.map(\.requiredSetCount).max(), required > 0, positions.count >= required else {
            return .partial
        }
        return credit.contains(where: \.adapted) ? .completedAdapted : .completed
    }

    /// First program session not yet done, with its week number. Nil when the block is finished.
    func nextSession(in program: Program) -> (week: Int, session: ProgramSession)? {
        let done = completedSessionIDs
        for week in program.weeks {
            if let session = week.sessions.first(where: { !done.contains($0.id) }) {
                return (week.number, session)
            }
        }
        return nil
    }

    func progress(in program: Program) -> (done: Int, total: Int) {
        let ids = program.weeks.flatMap { $0.sessions.map(\.id) }
        let done = completedSessionIDs
        return (ids.filter(done.contains).count, ids.count)
    }

    /// The most recent logged sets of an exercise, from its latest workout. For progression and prefill.
    func lastSets(of exerciseID: String) -> [LoggedSet] {
        guard let workout = lastWorkout(containing: exerciseID) else { return [] }
        return workout.log.filter { $0.exerciseID == exerciseID }.map { set in
            guard let units, let weight = set.result?.weight else { return set }
            var displayed = set
            displayed.result?.weight = workout.weightForDisplay(weight, in: units)
            return displayed
        }
    }

    func lastWorkout(containing exerciseID: String) -> CompletedWorkout? {
        workouts.last { workout in workout.log.contains { $0.exerciseID == exerciseID } }
    }

    // MARK: Personal records

    struct PersonalRecord: Hashable, Sendable {
        var exerciseID: String
        var bestReps: Int?
        var bestWeight: Double?
        var longestSeconds: Int?
        var date: Date
    }

    func personalRecords() -> [PersonalRecord] {
        recordSummary().records
    }

    /// Workouts that exceeded an earlier best, excluding initial benchmarks for each metric.
    func recordSummary() -> (records: [PersonalRecord], workoutIDs: Set<UUID>) {
        var records: [String: PersonalRecord] = [:]
        var workoutIDs = Set<UUID>()
        for workout in workouts {
            var previous: [String: PersonalRecord] = [:]
            for set in workout.log where !set.skipped {
                guard let result = set.result else { continue }
                let displayedWeight = result.weight.map { weight in
                    units.map { workout.weightForDisplay(weight, in: $0) } ?? weight
                }
                var record = records[set.exerciseID] ?? PersonalRecord(exerciseID: set.exerciseID, date: workout.date)
                let prior = previous[set.exerciseID] ?? record
                previous[set.exerciseID] = prior
                if let best = prior.bestReps, let reps = result.reps, reps > best {
                    workoutIDs.insert(workout.id)
                }
                if let best = prior.bestWeight, let weight = displayedWeight, weight > best {
                    workoutIDs.insert(workout.id)
                }
                if let best = prior.longestSeconds, let seconds = result.durationSeconds, seconds > best {
                    workoutIDs.insert(workout.id)
                }
                var improved = false
                if let reps = result.reps, reps > (record.bestReps ?? 0) { record.bestReps = reps; improved = true }
                if let weight = displayedWeight, weight > (record.bestWeight ?? 0) { record.bestWeight = weight; improved = true }
                if let seconds = result.durationSeconds, seconds > (record.longestSeconds ?? 0) { record.longestSeconds = seconds; improved = true }
                if improved { record.date = workout.date }
                records[set.exerciseID] = record
            }
        }
        return (records.values.sorted { $0.date > $1.date }, workoutIDs)
    }
}
