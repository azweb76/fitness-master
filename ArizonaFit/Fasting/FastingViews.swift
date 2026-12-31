import SwiftUI

struct TodayFastingProgress: View {
    let store: FastingStore
    @Environment(\.calendar) private var calendar

    var body: some View {
        NavigationLink {
            FastingDetailView(store: store)
        } label: {
            TimelineView(.everyMinute) { context in
                let now = max(context.date, Date())
                let count = store.state.completedThisWeek(at: now, calendar: calendar)
                let goal = store.state.weeklyGoal
                TodayGoalTile(title: "Fasting", progress: store.state.active?.progress(at: now),
                              innerProgress: Double(count) / Double(goal),
                              innerProgressColor: DesignTokens.complete,
                              pastGoalLabel: Self.pastGoalLabel(store.state, count: count, at: now)) {
                    Text("\(count.formatted()) of \(goal.formatted()) this week")
                        .font(.subheadline.weight(.semibold))
                    if count >= goal {
                        Label("Weekly goal reached", systemImage: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(DesignTokens.complete)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens fasting progress")
    }

    /// The week's fasts and the fast that's running each have a goal, and either can be passed.
    static func pastGoalLabel(_ state: FastingState, count: Int, at now: Date) -> String? {
        var parts: [String] = []
        if count > state.weeklyGoal { parts.append(String(localized: "Past your weekly goal")) }
        if state.active?.isPastGoal(at: now) == true { parts.append(String(localized: "Past this fast’s goal")) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

struct FastingTimerButton: View {
    let store: FastingStore
    @Environment(\.calendar) private var calendar
    @State private var confirmingEnd = false
    @State private var endRequest: FastingState.ActiveFast?
    @State private var timeEntry: FastingTimeEditor.Mode?

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            if let active = store.state.active {
                TimelineView(.periodic(from: active.startedAt, by: 60)) { context in
                    activeControls(for: active, at: max(context.date, Date()))
                }
                if let reason = store.state.reason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                startControls
            }
        }
        .controlSize(.large)
        .confirmationDialog("End this fast?", isPresented: $confirmingEnd, titleVisibility: .visible, presenting: endRequest) { fast in
            Button("End and log fast") {
                guard store.state.active == fast else { return }
                store.state.end(at: Date())
            }
            Button("Choose end time") { timeEntry = .end(fast) }
            Button("Discard fast", role: .destructive) { store.state.cancel(fast) }
            Button("Keep fasting", role: .cancel) {}
        }
        .sheet(item: $timeEntry) { mode in
            FastingTimeEditor(store: store, mode: mode)
        }
    }

    private func activeControls(for active: FastingState.ActiveFast, at now: Date) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            HStack {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    let elapsed = FastingText.duration(active.elapsed(at: now))
                    Label(elapsed, systemImage: "timer")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityLabel("Elapsed")
                        .accessibilityValue(elapsed)
                    if now < active.goalDate {
                        Text("\(FastingText.duration(active.goalDate.timeIntervalSince(now), roundingUp: true)) left")
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Duration goal reached", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(DesignTokens.complete)
                    }
                }
                .font(.footnote)
                .monospacedDigit()
                Spacer()
                Button("End fast") {
                    endRequest = active
                    confirmingEnd = true
                }
                .buttonStyle(.bordered)
            }
            if now < active.goalDate {
                let finish = active.goalDate.formatted(
                    calendar.isDateInToday(active.goalDate)
                        ? .dateTime.hour().minute()
                        : .dateTime.weekday(.abbreviated).hour().minute()
                )
                Text("Planned finish at \(finish)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var startControls: some View {
        HStack {
            Button {
                store.state.start(at: Date(), calendar: calendar)
            } label: {
                Label("Start fast", systemImage: "timer")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Menu {
                Button("Choose start time", systemImage: "clock") { timeEntry = .start }
                Button("Log past fast", systemImage: "calendar.badge.plus") { timeEntry = .completed }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Fasting options")
        }
    }
}

private struct FastingTimeEditor: View {
    enum Mode: Identifiable {
        case start
        case end(FastingState.ActiveFast)
        case completed

        var id: String {
            switch self {
            case .start: "start"
            case .end: "end"
            case .completed: "completed"
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .start: "Choose start time"
            case .end: "Choose end time"
            case .completed: "Log past fast"
            }
        }
    }

    let store: FastingStore
    let mode: Mode
    private let openedAt: Date
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date

    init(store: FastingStore, mode: Mode) {
        let now = Date()
        self.store = store
        self.mode = mode
        self.openedAt = now
        _start = State(initialValue: now)
        _end = State(initialValue: now)
    }

    private var entry: FastingState.ManualEntry {
        switch mode {
        case .start: .start(start)
        case .end(let fast): .end(fast, end)
        case .completed: .completed(start: start, end: end)
        }
    }

    var body: some View {
        let canSave = store.state.canLog(entry, now: openedAt)
        NavigationStack {
            Form {
                Section {
                    switch mode {
                    case .start:
                        DatePicker("Started", selection: $start, in: ...openedAt)
                    case .end(let fast):
                        LabeledContent("Started", value: fast.startedAt.formatted(date: .abbreviated, time: .shortened))
                        DatePicker("Ended", selection: $end, in: ...openedAt)
                    case .completed:
                        DatePicker("Started", selection: $start, in: ...openedAt)
                        DatePicker("Ended", selection: $end, in: ...openedAt)
                    }
                } footer: {
                    if !canSave {
                        Text(validationMessage)
                    }
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if store.state.log(entry, now: Date(), calendar: calendar) { dismiss() }
                    }
                    .disabled(!canSave)
                }
            }
        }
    }

    private var validationMessage: LocalizedStringKey {
        switch mode {
        case .end(let fast) where store.state.active != fast: "The active fast has changed. Reopen the timer to log its end."
        case .end: "Choose an end time after the fast started."
        case .completed where start >= end: "Choose a start time before the end time."
        default: "Choose times that don’t overlap another fast."
        }
    }
}

private struct FastingDetailView: View {
    let store: FastingStore
    @Environment(\.calendar) private var calendar

    var body: some View {
        List {
            Section {
                if let active = store.state.active {
                    TimelineView(.periodic(from: active.startedAt, by: 60)) { context in
                        let now = max(context.date, Date())
                        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                            ProgressView(value: active.progress(at: now))
                                .accessibilityLabel("Fasting progress")
                            if !store.state.isEnabled {
                                LabeledContent("Elapsed", value: FastingText.duration(active.elapsed(at: now)))
                            }
                            LabeledContent("Duration goal", value: FastingText.hours(active.goalHours))
                        }
                    }
                }
                if store.state.isEnabled { FastingTimerButton(store: store) }
            }
            Section("This week") {
                TimelineView(.everyMinute) { context in
                    weeklyProgress(at: max(context.date, Date()))
                }
                if let last = store.state.history.last {
                    LabeledContent("Last fast", value: FastingText.duration(last.endedAt.timeIntervalSince(last.fast.startedAt)))
                }
            }
            NavigationLink("Fasting settings") { FastingSettingsView(store: store) }
        }
        .navigationTitle("Fasting")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func weeklyProgress(at now: Date) -> some View {
        let count = store.state.completedThisWeek(at: now, calendar: calendar)
        let goal = store.state.weeklyGoal
        return VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text("\(count.formatted()) of \(goal.formatted()) this week")
                .font(.headline)
            HStack {
                ForEach(0..<goal, id: \.self) { index in
                    Image(systemName: index < count ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(index < count ? DesignTokens.complete : Color.secondary)
                }
            }
            .accessibilityHidden(true)
            if count >= goal {
                Label("Weekly goal reached", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(DesignTokens.complete)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum FastingText {
    static func hours(_ count: Int) -> String { duration(Double(count) * 3600) }

    static func duration(_ seconds: TimeInterval, roundingUp: Bool = false) -> String {
        let minutes = roundingUp ? ceil(max(0, seconds) / 60) : floor(max(0, seconds) / 60)
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    static func fasts(_ count: Int) -> String {
        count == 1 ? String(localized: "1 fast") : String(localized: "\(count.formatted()) fasts")
    }
}
