import SwiftUI

struct TrainingCalendarView: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.calendar) private var calendar
    @State private var weekOf = Date()
    @State private var weekdays = Set<Int>()
    @State private var pauseStart = Date()
    @State private var pauseEnd = Date()
    @State private var proposal: ScheduleReview?
    @State private var editFailed = false
    /// The workout tapped in the week.
    @State private var openEntryID: UUID?

    private var today: TrainingDay { TrainingDay(Date(), calendar: calendar) }
    private var completed: Set<UUID> { training.log.completedSessionIDs }
    private var activeIDs: Set<UUID> { Set(training.data.program?.weeks.flatMap(\.sessions).map(\.id) ?? []) }

    var body: some View {
        List {
            if let program = training.data.program {
                if let schedule = training.data.activeSchedule {
                    week(schedule)
                    if training.data.usesSavedPlans {
                        NavigationLink("Manage plans") { PlansView() }
                    } else if let custom = training.data.activeCustomPlan {
                        NavigationLink("Edit weekday rotation") { CustomTrainingPlanEditor(plan: custom) }
                    } else {
                        preferences(program)
                    }
                    if !training.data.usesSavedPlans, let move = schedule.suggestedMove(today: today, completed: completed,
                                                         activeIDs: activeIDs, calendar: calendar) {
                        Section("Missed session") {
                            Button {
                                if let revised = schedule.move(id: move.entry.id, to: move.day, today: today,
                                                               completed: completed, allowSwap: false, activeIDs: activeIDs) {
                                    review(revised)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    Text("Review suggested move")
                                    Text("\(move.entry.displayTitle(lowImpact: training.profile.lowImpact)) · \(move.day.date(in: calendar).formatted(date: .abbreviated, time: .omitted))")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    vacation(schedule)
                } else {
                    Text("Choose your training days to put your current plan on the calendar.")
                        .foregroundStyle(.secondary)
                    preferences(program)
                }
            } else {
                Text("Build a training plan before setting your schedule.").foregroundStyle(.secondary)
                NavigationLink("Plans") { PlansView() }
            }
        }
        .navigationDestination(item: $openEntryID) { CalendarSessionView(entryID: $0) }
        .navigationTitle("Training calendar")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadWeekdays()
            extendCustomCalendar()
        }
        .onChange(of: weekOf) { extendCustomCalendar() }
        .sheet(item: $proposal, onDismiss: loadWeekdays) { review in
            ScheduleReviewSheet(review: review) {
                editFailed = !training.saveSchedule(review.proposed, replacing: review.original, completed: review.completed)
                proposal = nil
            }
        }
        .alert("Schedule could not be saved", isPresented: $editFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Review the latest calendar and try again.")
        }
    }

    private func week(_ schedule: TrainingSchedule) -> some View {
        let start = calendar.dateInterval(of: .weekOfYear, for: weekOf)?.start ?? weekOf
        return Section {
            HStack {
                Button { changeWeek(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous week")
                Spacer()
                Button { weekOf = Date() } label: { Text("This week") }
                Spacer()
                Button { changeWeek(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next week")
            }
            .buttonStyle(.borderless)
            ForEach(TrainingDay.week(containing: weekOf, calendar: calendar), id: \.self) { day in
                let entries = schedule.entries.filter { $0.day == day }
                let misses = schedule.entries.filter { $0.day != day && $0.missedDays.contains(day) }
                VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                    HStack {
                        Text(day.date(in: calendar).formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.subheadline.weight(.semibold))
                        if day == today {
                            Text("Today").font(.caption.weight(.semibold)).foregroundStyle(DesignTokens.accent)
                        }
                    }
                    if entries.isEmpty && misses.isEmpty {
                        Text(statusTitle(schedule.status(onEmptyDay: day)))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        let status = schedule.status(of: entry, today: today, log: training.log, calendar: calendar)
                        // A button, not a link: a day with two workouts is one row, and a list turns a row
                        // with links into one big link that always opens the last.
                        Button { openEntryID = entry.id } label: { sessionLabel(entry, status: status) }
                            .buttonStyle(.plain)
                    }
                    ForEach(misses) { entry in
                        Button { openEntryID = entry.id } label: {
                            HStack(spacing: DesignTokens.spaceXS) {
                                Text("\(entry.displayTitle(lowImpact: training.profile.lowImpact)) · Missed, rescheduled")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                OpensIndicator()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, DesignTokens.spaceXXS)
            }
        } header: {
            Text("Week of \(start.formatted(date: .abbreviated, time: .omitted))")
        }
    }

    private func sessionLabel(_ entry: TrainingSchedule.Entry, status: TrainingSchedule.Status) -> some View {
        HStack(spacing: DesignTokens.spaceXS) {
            // The plan's name lines up under the workout's name, not under its icon.
            Label {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text(entry.displayTitle(lowImpact: training.profile.lowImpact))
                    if let name = training.data.planTitle(for: entry.planID) {
                        Text(name).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: entry.kind.symbol)
            }
            Spacer()
            if status != .planned { Text(statusTitle(status)).foregroundStyle(.secondary) }
            OpensIndicator()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func preferences(_ program: Program) -> some View {
        Section {
            ForEach((0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }, id: \.self) { day in
                Toggle(calendar.weekdaySymbols[day - 1], isOn: Binding(
                    get: { weekdays.contains(day) },
                    set: { selected in
                        if selected { weekdays.insert(day) } else { weekdays.remove(day) }
                    }))
            }
            Button("Review training days") {
                var schedule = training.data.trainingSchedule ?? TrainingSchedule(
                    programID: program.id, weekdays: weekdays, updatedAt: Date())
                schedule.weekdays = weekdays
                schedule.arrange(program: program, from: today, completed: completed, calendar: calendar)
                review(schedule)
            }
            .disabled(!(3...6).contains(weekdays.count) || weekdays == training.data.activeSchedule?.weekdays)
        } header: {
            Text("Preferred training days")
        } footer: {
            Text("Select 3 to 6 weekdays. Changing your days updates the dates of upcoming sessions and keeps the current workout prescriptions.")
        }
    }

    private func vacation(_ schedule: TrainingSchedule) -> some View {
        Section("Pause or vacation") {
            let upcoming = schedule.pauses.filter { $0.end >= today }
            ForEach(Array(upcoming.enumerated()), id: \.offset) { _, pause in
                LabeledContent("Paused", value: "\(pause.start.date(in: calendar).formatted(date: .abbreviated, time: .omitted)) – \(pause.end.date(in: calendar).formatted(date: .abbreviated, time: .omitted))")
            }
            DatePicker("From", selection: $pauseStart, in: today.date(in: calendar)..., displayedComponents: .date)
            DatePicker("Through", selection: $pauseEnd,
                       in: max(today.date(in: calendar), calendar.startOfDay(for: pauseStart))..., displayedComponents: .date)
            Button("Review pause") {
                let pause = TrainingSchedule.Pause(start: TrainingDay(pauseStart, calendar: calendar),
                                                   end: TrainingDay(pauseEnd, calendar: calendar))
                if let revised = schedule.pausing(pause, today: today, completed: completed, activeIDs: activeIDs,
                                                  calendar: calendar, preservesWeekdayRotation: training.data.usesSavedPlans || training.data.activeCustomPlan != nil) {
                    review(revised)
                }
            }
            .disabled(TrainingDay(pauseEnd, calendar: calendar) < TrainingDay(pauseStart, calendar: calendar) ||
                      TrainingDay(pauseEnd, calendar: calendar) > today.adding(366, calendar: calendar))
        }
        .onChange(of: pauseStart) { _, start in
            if TrainingDay(pauseEnd, calendar: calendar) < TrainingDay(start, calendar: calendar) { pauseEnd = start }
        }
    }

    private func review(_ proposed: TrainingSchedule) {
        proposal = ScheduleReview(original: training.data.trainingSchedule, proposed: proposed, completed: completed)
    }

    private func loadWeekdays() {
        weekdays = training.data.activeSchedule?.weekdays ??
            TrainingSchedule.defaultWeekdays(frequency: training.profile.daysPerWeek)
    }

    private func extendCustomCalendar() {
        guard let last = TrainingDay.week(containing: weekOf, calendar: calendar).last else { return }
        training.extendCustomCalendar(through: last, calendar: calendar)
    }

    private func changeWeek(_ weeks: Int) {
        weekOf = calendar.date(byAdding: .weekOfYear, value: weeks, to: weekOf) ?? weekOf
    }
}

struct TrainingWeekOverview: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let now: Date
    /// The day tapped in the week strip. The list that shows this section opens it with `weekDayDestination`.
    @Binding var openDay: TrainingDay?

    var body: some View {
        Section("This week") {
            if let schedule = training.data.activeSchedule {
                let days = TrainingDay.week(containing: now, calendar: calendar)
                if dynamicTypeSize.isAccessibilitySize {
                    ForEach(days, id: \.self) { day in
                        let info = dayInfo(day, schedule: schedule)
                        sessionLink(day, schedule: schedule) {
                            LabeledContent(day.date(in: calendar).formatted(.dateTime.weekday(.wide).day()), value: info.title)
                        }
                    }
                } else {
                    // One list row holds all seven days. A list turns a row with navigation links into one big link,
                    // so a tap anywhere opened the last day with a workout (Dec 31 opened Jan 2). Plain buttons
                    // each keep their own tap, and the day they set is opened by the list.
                    HStack(spacing: DesignTokens.spaceXS) {
                        ForEach(days, id: \.self) { day in
                            if Self.opensSomething(on: day, in: training.data) {
                                Button { openDay = day } label: { dayCell(day, schedule: schedule) }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(.isButton)
                            } else {
                                dayCell(day, schedule: schedule)
                            }
                        }
                    }
                }
            }
            NavigationLink {
                TrainingCalendarView()
            } label: {
                Label("Training calendar", systemImage: "calendar")
            }
        }
    }

    @ViewBuilder
    private func sessionLink<Label: View>(_ day: TrainingDay, schedule: TrainingSchedule,
                                          @ViewBuilder label: () -> Label) -> some View {
        if Self.opensSomething(on: day, in: training.data) {
            NavigationLink {
                WeekDayView(day: day, in: training.data)
            } label: { label() }
        } else {
            label()
        }
    }

    /// The workouts that tapping this day opens: every one on it, done or not, or else the ones missed on it and
    /// moved to another day. Always the tapped day's own, never another day's.
    static func entriesOpened(on day: TrainingDay, in data: TrainingData) -> [TrainingSchedule.Entry] {
        let all = data.activeSchedule?.entries ?? []
        let entries = all.filter { $0.day == day }
        return entries.isEmpty ? all.filter { $0.missedDays.contains(day) } : entries
    }

    static func opensSomething(on day: TrainingDay, in data: TrainingData) -> Bool {
        !entriesOpened(on: day, in: data).isEmpty
    }

    private func dayCell(_ day: TrainingDay, schedule: TrainingSchedule) -> some View {
        let date = day.date(in: calendar)
        let today = day == TrainingDay(now, calendar: calendar)
        let info = dayInfo(day, schedule: schedule)
        return VStack(spacing: DesignTokens.spaceXXS) {
            Text(date, format: .dateTime.weekday(.narrow)).font(.caption2)
            Text(date, format: .dateTime.day()).font(.subheadline.weight(today ? .bold : .medium))
                .monospacedDigit()
            Image(systemName: info.symbol).font(.caption)
                .foregroundStyle(today ? DesignTokens.accent : Color.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .contentShape(Rectangle())
        .background(today ? DesignTokens.accent.opacity(0.12) : Color.clear,
                    in: RoundedRectangle(cornerRadius: DesignTokens.cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())), \(info.title)")
        .accessibilityAddTraits(today ? .isSelected : [])
    }

    private func dayInfo(_ day: TrainingDay, schedule: TrainingSchedule) -> (title: String, symbol: String) {
        let entries = schedule.entries.filter { $0.day == day }
        if entries.count > 1 { return (String(localized: "\(entries.count) workouts"), "rectangle.stack") }
        if let entry = entries.first {
            let status = schedule.status(of: entry, today: TrainingDay(now, calendar: calendar),
                                         log: training.log, calendar: calendar)
            let name = entry.displayTitle(lowImpact: training.profile.lowImpact)
            switch status {
            case .complete: return (String(localized: "\(name), complete"), "checkmark.circle.fill")
            case .completedLate: return (String(localized: "\(name), completed later"), "checkmark.circle")
            case .missed: return (String(localized: "\(name), missed"), "exclamationmark.circle")
            default: return (name, entry.kind.symbol)
            }
        }
        if schedule.entries.contains(where: { $0.missedDays.contains(day) }) {
            return (String(localized: "Missed, rescheduled"), "exclamationmark.circle")
        }
        let status = schedule.status(onEmptyDay: day)
        return (statusTitle(status), status == .paused ? "pause.circle" : "minus")
    }
}

/// What a tapped day in "This week" opens: its one workout, or the list of its workouts.
struct WeekDayView: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.calendar) private var calendar
    /// The day's one workout when it was opened. Kept, so moving it to another day doesn't swap the screen
    /// for whatever is on this day now.
    @State private var onlyEntryID: UUID?
    let day: TrainingDay

    init(day: TrainingDay, in data: TrainingData) {
        self.day = day
        let entries = TrainingWeekOverview.entriesOpened(on: day, in: data)
        _onlyEntryID = State(initialValue: entries.count == 1 ? entries.first?.id : nil)
    }

    var body: some View {
        if let onlyEntryID {
            CalendarSessionView(entryID: onlyEntryID)
        } else {
            List(TrainingWeekOverview.entriesOpened(on: day, in: training.data)) { entry in
                NavigationLink {
                    CalendarSessionView(entryID: entry.id)
                } label: {
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text(entry.displayTitle(lowImpact: training.profile.lowImpact))
                        if let plan = training.data.planTitle(for: entry.planID) {
                            Text(plan).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(day.date(in: calendar).formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
        }
    }
}

extension View {
    /// Opens the day tapped in a `TrainingWeekOverview`. Put it on the list, outside its rows.
    func weekDayDestination(_ openDay: Binding<TrainingDay?>, in data: TrainingData) -> some View {
        navigationDestination(item: openDay) { day in WeekDayView(day: day, in: data) }
    }
}

/// The chevron on a row that opens something without being a list's own link.
struct OpensIndicator: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}

/// A workout on the calendar, whatever its state: its exercises, what was logged for it, and starting or moving it
/// while it can still be done.
struct CalendarSessionView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @Environment(\.calendar) private var calendar
    @State private var destination = Date()
    @State private var proposal: ScheduleReview?
    @State private var selectedImport: ExternalWorkout?
    @State private var confirmingImport = false
    @State private var editFailed = false
    @State private var editing: CustomWorkoutEdit?
    let entryID: UUID

    var body: some View {
        List {
            if let schedule = training.data.activeSchedule,
               let entry = schedule.entries.first(where: { $0.id == entryID }) {
                let session = training.data.programSession(id: entryID)
                let saved = training.data.savedWorkout(for: entry)
                let today = TrainingDay(Date(), calendar: calendar)
                let completed = training.log.completedSessionIDs
                let status = schedule.status(of: entry, today: today, log: training.log, calendar: calendar)
                let startable = session.flatMap { session in
                    schedule.allows(today) && !completed.contains(entry.id) && app.canStartPlanSession(session) ? session : nil
                }
                Section {
                    LabeledContent(statusTitle(status), value: entry.day.date(in: calendar).formatted(date: .long, time: .omitted))
                    if let name = training.data.planTitle(for: entry.planID) {
                        LabeledContent("Plan", value: name)
                    }
                    if let id = session?.equipmentLocationID ?? saved?.equipmentLocationID {
                        LabeledContent("Location", value: training.profile.equipmentLocation(id)?.displayName
                                       ?? String(localized: "Unavailable"))
                    }
                    if let startable {
                        Button(entry.day > today ? "Do workout early" : "Start") {
                            app.start(startable, skipPreview: entry.day <= today)
                        }
                    }
                }
                logged
                if let startable {
                    let remaining = training.log.prescription(for: startable).plan
                    let plan = saved?.linking(remaining) ?? remaining
                    let prepared = startable.kind == .benchmark ? app.benchmarkPreparation(for: plan)
                        : app.previewPrescription(for: plan, equipmentLocationID: startable.equipmentLocationID)
                    // A workout already started keeps its exercises, so what was logged still counts toward it.
                    let keepsOldPlan = saved.map { $0.linking(startable.plan) != $0.plan } ?? false
                    exercises(prepared.plan, saved: saved, keepsOldPlan: keepsOldPlan)
                        .environment(\.exerciseLocationID, session?.equipmentLocationID ?? saved?.equipmentLocationID)
                    MovementSubstitutionSections(prescription: prepared)
                    imports(entry)
                    moving(schedule, today: today, completed: completed)
                } else if let plan = saved?.plan ?? session?.plan {
                    exercises(plan, saved: saved)
                        .environment(\.exerciseLocationID, session?.equipmentLocationID ?? saved?.equipmentLocationID)
                } else if !training.data.workouts.contains(where: { $0.programSessionID == entryID }) {
                    // With a log, "What you did" has the exercises.
                    exercises(nil, saved: nil)
                }
            } else {
                Text("This workout is no longer on your calendar.").foregroundStyle(.secondary)
            }
        }
        .sheet(item: $editing) { CustomWorkoutEditor(workout: $0.workout, editing: $0.itemID) }
        .navigationTitle(training.data.activeSchedule?.entries.first(where: { $0.id == entryID })
            .map { $0.displayTitle(lowImpact: training.profile.lowImpact) } ?? String(localized: "Scheduled session"))
        .sheet(item: $proposal) { review in
            ScheduleReviewSheet(review: review) {
                editFailed = !training.saveSchedule(review.proposed, replacing: review.original, completed: review.completed)
                proposal = nil
            }
        }
        .alert("Calendar could not be updated", isPresented: $editFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    /// What was done for this workout: in the app, or an Apple Health workout credited to it.
    @ViewBuilder
    private var logged: some View {
        let units = training.profile.units
        let workouts = training.data.workouts.filter { $0.programSessionID == entryID }.sorted { $0.date > $1.date }
        let imported = training.allowsOwnerServices ? health.externalWorkouts.filter {
            training.data.importedSessionCredits[$0.id]?.sessionID == entryID
        } : []
        if !workouts.isEmpty || !imported.isEmpty {
            Section("What you did") {
                ForEach(workouts) { workout in
                    NavigationLink {
                        WorkoutLogDetailView(workout: workout, units: units)
                    } label: {
                        HistoryRow(entry: .app(workout), units: units)
                    }
                }
                ForEach(imported) { workout in
                    NavigationLink {
                        HealthWorkoutDetailView(workout: workout, units: units)
                    } label: {
                        HistoryRow(entry: .health(workout), units: units)
                    }
                }
            }
        }
    }

    /// The workout's exercises. In a saved workout each one opens that workout's settings for it.
    private func exercises(_ plan: WorkoutPlan?, saved: CustomWorkout?, keepsOldPlan: Bool = false) -> some View {
        Section {
            if let plan, !plan.blocks.isEmpty {
                ForEach(plan.blocks.indices, id: \.self) { index in
                    if let rounds = PlanText.superset(in: plan, containing: index) {
                        let range = plan.blockRange(containing: index)
                        if index == range.lowerBound {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Label("Superset", systemImage: "rectangle.stack").font(.subheadline.weight(.semibold))
                                Text(rounds).font(.caption).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                            .supersetRowBackground(start: true)
                        }
                        exerciseRow(at: index, in: plan, saved: saved)
                            .supersetRowBackground(end: index == range.upperBound - 1)
                    } else {
                        exerciseRow(at: index, in: plan, saved: saved)
                    }
                }
            } else {
                Text("The exercises for this workout are no longer saved.").foregroundStyle(.secondary)
            }
            if let saved {
                Button("Edit workout", systemImage: "pencil") { editing = CustomWorkoutEdit(workout: saved) }
            }
        } header: {
            Text("Exercises")
        } footer: {
            if keepsOldPlan {
                Text("You’ve already started this workout, so it keeps the exercises it had. Your edits apply the next time it’s scheduled.")
            } else if saved != nil {
                Text("Edits to this workout apply wherever you’ve scheduled it.")
            }
        }
    }

    @ViewBuilder
    private func exerciseRow(at index: Int, in plan: WorkoutPlan, saved: CustomWorkout?) -> some View {
        let block = plan.blocks[index]
        if let saved {
            Button { editing = CustomWorkoutEdit(workout: saved, itemID: saved.itemID(for: block)) } label: {
                HStack {
                    exerciseLabel(at: index, in: plan)
                    Spacer()
                    OpensIndicator()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit exercise")
        } else {
            ExerciseLink(exerciseID: block.exerciseID) { exerciseLabel(at: index, in: plan) }
        }
    }

    /// Shows every target the editor can change, so an edit is never missing here.
    private func exerciseLabel(at index: Int, in plan: WorkoutPlan) -> some View {
        let block = plan.blocks[index]
        let exercise = ExerciseLibrary.bundled.exercise(id: block.exerciseID)
        return Label {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(exercise?.name ?? block.exerciseID)
                Text(PlanText.sets(block, format: plan.interval?.format)).font(.caption).foregroundStyle(.secondary)
                if let load = PlanText.load(block, units: training.profile.units) {
                    Text(load).font(.caption).foregroundStyle(.secondary)
                }
                if let effort = PlanText.effort(block) {
                    Text(effort).font(.caption).foregroundStyle(.secondary)
                }
                if let zone = plan.heartRateZone(at: index) {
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

    private func moving(_ schedule: TrainingSchedule, today: TrainingDay, completed: Set<UUID>) -> some View {
        let day = TrainingDay(destination, calendar: calendar)
        let activeIDs = Set(training.data.program?.weeks.flatMap(\.sessions).map(\.id) ?? [])
        let planID = schedule.entries.first { $0.id == entryID }?.planID
        let end = training.data.customTrainingPlans.first { $0.id == planID }.flatMap {
            training.data.planEndDay($0, calendar: calendar)
        }
        let allowsDay = schedule.allows(day) && (end.map { day <= $0 } ?? true)
        let proposed = allowsDay ? schedule.move(id: entryID, to: day, today: today, completed: completed,
                                                 allowSwap: true, activeIDs: activeIDs) : nil
        let occupied = schedule.entries.contains { $0.id != entryID && $0.day == day && $0.planID == planID }
        return Section("Move session") {
            DatePicker("New day", selection: $destination, in: today.date(in: calendar)..., displayedComponents: .date)
            Button(occupied ? "Review swap" : "Review move") {
                if let proposed {
                    proposal = ScheduleReview(original: schedule, proposed: proposed, completed: completed)
                }
            }
            .disabled(proposed == nil)
            if !allowsDay {
                Text("Choose a day on or before the plan end date.").font(.footnote).foregroundStyle(.secondary)
            } else if proposed == nil, occupied || schedule.isPaused(day) {
                Text("Choose a free training day, or swap two upcoming sessions.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func imports(_ entry: TrainingSchedule.Entry) -> some View {
        if training.allowsOwnerServices && entry.kind != .benchmark {
            let candidates = health.externalWorkouts.filter { training.canCredit($0, to: entry) }
            Section {
                if candidates.isEmpty {
                    Text("No matching Apple Health workouts are available.").foregroundStyle(.secondary)
                } else {
                    ForEach(candidates) { workout in
                        Button {
                            selectedImport = workout
                            confirmingImport = true
                        } label: {
                            LabeledContent(workout.activityName,
                                           value: workout.startDate.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                }
            } header: {
                Text("Credit an imported workout")
            } footer: {
                Text("Link a matching workout to complete this session. It will still appear once in your workout history.")
            }
            .confirmationDialog("Complete this session with the selected workout?", isPresented: $confirmingImport) {
                Button("Credit workout") {
                    if let selectedImport { editFailed = !training.creditImportedWorkout(selectedImport, to: entry) }
                }
            }
        }
    }
}

private struct ScheduleReview: Identifiable {
    let id = UUID()
    let original: TrainingSchedule?
    let proposed: TrainingSchedule
    let completed: Set<UUID>

    var changedEntries: [TrainingSchedule.Entry] {
        let previous = original?.entries ?? []
        return proposed.entries.filter { entry in previous.first { $0.id == entry.id }?.day != entry.day }
            .sorted { $0.day < $1.day }
    }

    var removedEntries: [TrainingSchedule.Entry] {
        let retained = Set(proposed.entries.map(\.id))
        return (original?.entries ?? []).filter { !retained.contains($0.id) }.sorted { $0.day < $1.day }
    }
}

private struct ScheduleReviewSheet: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    let review: ScheduleReview
    let apply: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if review.proposed.weekdays != review.original?.weekdays {
                    LabeledContent("Sessions per week", value: review.proposed.weekdays.count.formatted())
                }
                let pauses = review.proposed.pauses.filter { review.original?.pauses.contains($0) != true }
                ForEach(Array(pauses.enumerated()), id: \.offset) { _, pause in
                    LabeledContent("Pause", value: "\(formatted(pause.start)) – \(formatted(pause.end))")
                }
                ForEach(review.changedEntries) { entry in
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text(entry.displayTitle(lowImpact: training.profile.lowImpact))
                        if let old = review.original?.entries.first(where: { $0.id == entry.id }) {
                            Text("\(formatted(old.day)) → \(formatted(entry.day))").foregroundStyle(.secondary)
                        } else {
                            Text(formatted(entry.day)).foregroundStyle(.secondary)
                        }
                    }
                }
                if !review.removedEntries.isEmpty {
                    Section("Beyond the plan end date") {
                        ForEach(review.removedEntries) { entry in
                            LabeledContent(entry.displayTitle(lowImpact: training.profile.lowImpact),
                                           value: "Removed from calendar")
                        }
                    }
                }
            }
            .navigationTitle("Review schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Apply", action: apply) }
            }
        }
    }

    private func formatted(_ day: TrainingDay) -> String {
        day.date(in: calendar).formatted(date: .abbreviated, time: .omitted)
    }
}

func statusTitle(_ status: TrainingSchedule.Status) -> String {
    switch status {
    case .planned: String(localized: "Planned")
    case .complete: String(localized: "Complete")
    case .completedLate: String(localized: "Missed, completed later")
    case .missed: String(localized: "Missed")
    case .rest: String(localized: "Rest day")
    case .paused: String(localized: "Paused")
    case .planEnded: String(localized: "Plan ended")
    }
}
