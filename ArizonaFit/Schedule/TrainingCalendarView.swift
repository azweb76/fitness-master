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

    private var today: TrainingDay { TrainingDay(Date(), calendar: calendar) }
    private var completed: Set<UUID> { training.log.completedSessionIDs }
    private var activeIDs: Set<UUID> { Set(training.data.program?.weeks.flatMap(\.sessions).map(\.id) ?? []) }

    var body: some View {
        List {
            if let program = training.data.program {
                if let schedule = training.data.activeSchedule {
                    week(schedule)
                    if let move = schedule.suggestedMove(today: today, completed: completed,
                                                         activeIDs: activeIDs, calendar: calendar) {
                        Section("Missed session") {
                            Button {
                                if let revised = schedule.move(id: move.entry.id, to: move.day, today: today,
                                                               completed: completed, allowSwap: false, activeIDs: activeIDs) {
                                    review(revised)
                                }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text("Review suggested move")
                                    Text("\(kindTitle(move.entry.kind)) · \(move.day.date(in: calendar).formatted(date: .abbreviated, time: .omitted))")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    vacation(schedule)
                } else {
                    Text("Choose your training days to put your current plan on the calendar.")
                        .foregroundStyle(.secondary)
                }
                preferences(program)
            } else {
                Text("Build a training plan before setting your schedule.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Training calendar")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { loadWeekdays() }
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
        let first = TrainingDay(start, calendar: calendar)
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
            ForEach((0..<7).map { first.adding($0, calendar: calendar) }, id: \.self) { day in
                let entries = schedule.entries.filter { $0.day == day }
                let misses = schedule.entries.filter { $0.day != day && $0.missedDays.contains(day) }
                VStack(alignment: .leading, spacing: 8) {
                    Text(day.date(in: calendar).formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                    if entries.isEmpty && misses.isEmpty {
                        Text(statusTitle(schedule.isPaused(day) ? .paused : .rest)).foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        let status = schedule.status(of: entry, today: today, log: training.log, calendar: calendar)
                        if activeIDs.contains(entry.id), !completed.contains(entry.id) {
                            NavigationLink {
                                CalendarSessionView(entryID: entry.id)
                            } label: {
                                sessionLabel(entry, status: status)
                            }
                        } else {
                            sessionLabel(entry, status: status)
                        }
                    }
                    ForEach(misses) { entry in
                        Text("\(kindTitle(entry.kind)) · Missed, rescheduled")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Week of \(start.formatted(date: .abbreviated, time: .omitted))")
        }
    }

    private func sessionLabel(_ entry: TrainingSchedule.Entry, status: TrainingSchedule.Status) -> some View {
        HStack {
            Label(kindTitle(entry.kind), systemImage: entry.kind.symbol)
            Spacer()
            Text(statusTitle(status)).foregroundStyle(.secondary)
        }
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
                                                  calendar: calendar) {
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

    private func changeWeek(_ weeks: Int) {
        weekOf = calendar.date(byAdding: .weekOfYear, value: weeks, to: weekOf) ?? weekOf
    }
}

private struct CalendarSessionView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @Environment(\.calendar) private var calendar
    @State private var destination = Date()
    @State private var proposal: ScheduleReview?
    @State private var selectedImport: ExternalWorkout?
    @State private var confirmingImport = false
    @State private var editFailed = false
    let entryID: UUID

    var body: some View {
        List {
            if let schedule = training.data.activeSchedule,
               let entry = schedule.entries.first(where: { $0.id == entryID }),
               let session = training.data.program?.weeks.flatMap(\.sessions).first(where: { $0.id == entryID }) {
                let today = TrainingDay(Date(), calendar: calendar)
                let completed = training.log.completedSessionIDs
                let status = schedule.status(of: entry, today: today, log: training.log, calendar: calendar)
                let isComplete = completed.contains(entry.id)
                Section {
                    LabeledContent(statusTitle(status), value: entry.day.date(in: calendar).formatted(date: .long, time: .omitted))
                    if !isComplete {
                        Button(entry.day > today ? "Do workout early" : "Preview workout") { app.start(session) }
                    }
                }
                if !isComplete {
                    moving(schedule, today: today, completed: completed)
                    imports(entry)
                }
            }
        }
        .navigationTitle(training.data.activeSchedule?.entries.first(where: { $0.id == entryID })
            .map { kindTitle($0.kind) } ?? String(localized: "Scheduled session"))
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

    private func moving(_ schedule: TrainingSchedule, today: TrainingDay, completed: Set<UUID>) -> some View {
        let day = TrainingDay(destination, calendar: calendar)
        let activeIDs = Set(training.data.program?.weeks.flatMap(\.sessions).map(\.id) ?? [])
        let proposed = schedule.move(id: entryID, to: day, today: today, completed: completed,
                                     allowSwap: true, activeIDs: activeIDs)
        let occupied = schedule.entries.contains { $0.id != entryID && $0.day == day }
        return Section("Move session") {
            DatePicker("New day", selection: $destination, in: today.date(in: calendar)..., displayedComponents: .date)
            Button(occupied ? "Review swap" : "Review move") {
                if let proposed {
                    proposal = ScheduleReview(original: schedule, proposed: proposed, completed: completed)
                }
            }
            .disabled(proposed == nil)
            if proposed == nil, occupied || schedule.isPaused(day) {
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
}

private struct ScheduleReviewSheet: View {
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
                    VStack(alignment: .leading) {
                        Text(kindTitle(entry.kind))
                        if let old = review.original?.entries.first(where: { $0.id == entry.id }) {
                            Text("\(formatted(old.day)) → \(formatted(entry.day))").foregroundStyle(.secondary)
                        } else {
                            Text(formatted(entry.day)).foregroundStyle(.secondary)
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

private func kindTitle(_ kind: SessionKind) -> String {
    String(localized: String.LocalizationValue(kind.title))
}

private func statusTitle(_ status: TrainingSchedule.Status) -> String {
    switch status {
    case .planned: String(localized: "Planned")
    case .complete: String(localized: "Complete")
    case .completedLate: String(localized: "Missed, completed later")
    case .missed: String(localized: "Missed")
    case .rest: String(localized: "Rest day")
    case .paused: String(localized: "Paused")
    }
}
