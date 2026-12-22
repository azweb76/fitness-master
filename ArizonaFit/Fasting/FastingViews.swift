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
                TodayGoalTile(title: "Fasting", progress: Double(count) / Double(goal)) {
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
}

struct FastingTimerButton: View {
    let store: FastingStore
    @Environment(\.calendar) private var calendar
    @State private var confirmingEnd = false

    var body: some View {
        HStack {
            if let active = store.state.active {
                TimelineView(.periodic(from: active.startedAt, by: 60)) { context in
                    let now = max(context.date, Date())
                    if now < active.goalDate {
                        Text("\(FastingText.duration(active.goalDate.timeIntervalSince(now), roundingUp: true)) left")
                    } else {
                        Label("Duration goal reached", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(DesignTokens.complete)
                    }
                }
                .font(.subheadline)
                .monospacedDigit()
                Spacer()
                Button("End fast") { confirmingEnd = true }
                    .buttonStyle(.bordered)
            } else {
                Button {
                    store.state.start(at: Date(), calendar: calendar)
                } label: {
                    Label("Start fast", systemImage: "timer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
        .confirmationDialog("End this fast?", isPresented: $confirmingEnd, titleVisibility: .visible) {
            Button("End and log fast") { store.state.end(at: Date()) }
            Button("Cancel", role: .cancel) {}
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
                            LabeledContent("Elapsed", value: FastingText.duration(active.elapsed(at: now)))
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
