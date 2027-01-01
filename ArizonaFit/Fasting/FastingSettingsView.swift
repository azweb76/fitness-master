import SwiftUI

struct FastingSettingsView: View {
    @Bindable var store: FastingStore
    @Environment(\.calendar) private var calendar
    @AppStorage(WakingHours.storageKey) private var savedHours = 0
    @State private var checkingPermission = false
    @State private var permissionUnavailable = false

    var body: some View {
        Form {
            Section {
                Toggle("Track fasting", isOn: $store.state.isEnabled)
                    .disabled(store.state.active != nil)
                if store.state.isEnabled {
                    Stepper(value: $store.state.goalHours, in: FastingState.durationRange) {
                        LabeledContent("Default duration", value: FastingText.hours(store.state.goalHours))
                    }
                    Stepper(value: $store.state.weeklyGoal, in: 1...7) {
                        LabeledContent("Weekly goal", value: FastingText.fasts(store.state.weeklyGoal))
                    }
                    TextField("Why I fast (optional)", text: reason)
                }
            } footer: {
                if store.state.active != nil {
                    Text("Duration changes apply to your next fast.")
                } else if store.state.isEnabled {
                    Text("A fast counts toward your weekly goal when you end it after reaching its duration goal.")
                }
            }

            if store.state.isEnabled {
                Section {
                    DisclosureGroup {
                        ForEach(weekdays, id: \.self) { day in
                            Toggle(calendar.weekdaySymbols[day - 1], isOn: weekdayBinding(day))
                        }
                    } label: {
                        LabeledContent("Planned days", value: plannedDays)
                    }
                    if !selectedWeekdays.isEmpty {
                        DatePicker("Planned start", selection: plannedStart, displayedComponents: .hourAndMinute)
                        if let hours = WakingHours(rawValue: savedHours) {
                            Button("Align default fast with wake time") { store.state.planToEnd(at: hours.wakeMinute) }
                        }
                        ForEach(selectedWeekdays, id: \.self) { day in
                            Picker(selection: durationBinding(day)) {
                                Text("Default (\(FastingText.hours(store.state.goalHours)))").tag(nil as Int?)
                                ForEach(FastingState.durationRange, id: \.self) { hours in
                                    Text(FastingText.hours(hours)).tag(Optional(hours))
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    Text(calendar.weekdaySymbols[day - 1])
                                    let end = store.state.plannedEndMinute(on: day)
                                    let time = clockTime(end).formatted(date: .omitted, time: .shortened)
                                    let endLabel: LocalizedStringKey = end < store.state.plannedStartMinute
                                        ? "Ends next day at \(time)" : "Ends at \(time)"
                                    Text(endLabel)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Schedule")
                } footer: {
                    Text("Pick a duration for each planned day. Today uses the goal for the day you start, or your default on other days.")
                }

                Section {
                    if !store.state.plannedWeekdays.isEmpty {
                        Toggle("Remind me at my planned start", isOn: reminderBinding(\.remindAtPlannedStart))
                    }
                    Toggle("Notify me when I reach my duration goal", isOn: reminderBinding(\.remindAtGoal))
                    if permissionUnavailable {
                        Text("Allow ArizonaFit notifications in iPhone Settings to receive reminders.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    if !selectedWeekdays.isEmpty {
                        Text("Get a “Ready to start your fast?” reminder at your planned start time on fasting days.")
                    }
                }
                .disabled(checkingPermission)
            }
        }
        .navigationTitle("Fasting")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if store.state.remindAtGoal || !store.state.startReminderDays.isEmpty {
                permissionUnavailable = await ReminderScheduler.isDenied()
            }
        }
    }

    private var weekdays: [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    private var selectedWeekdays: [Int] {
        weekdays.filter { store.state.plannedWeekdays.contains($0) }
    }

    private var reason: Binding<String> {
        Binding(get: { store.state.reason ?? "" }, set: { store.state.reason = $0.isEmpty ? nil : $0 })
    }

    private var plannedDays: String {
        if selectedWeekdays.isEmpty { return String(localized: "None") }
        return selectedWeekdays.map { calendar.shortWeekdaySymbols[$0 - 1] }.formatted(.list(type: .and))
    }

    private func durationBinding(_ day: Int) -> Binding<Int?> {
        Binding(get: { store.state.weekdayDurations?[day] }, set: { store.state.setDuration($0, on: day) })
    }

    private func weekdayBinding(_ day: Int) -> Binding<Bool> {
        Binding(get: { store.state.plannedWeekdays.contains(day) }, set: { isSelected in
            if isSelected {
                store.state.plannedWeekdays.insert(day)
            } else {
                store.state.plannedWeekdays.remove(day)
            }
        })
    }

    private var plannedStart: Binding<Date> {
        Binding(get: { clockTime(store.state.plannedStartMinute) }, set: { date in
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            if let hour = parts.hour, let minute = parts.minute {
                store.state.plannedStartMinute = hour * 60 + minute
            }
        })
    }

    private func clockTime(_ minute: Int) -> Date {
        let reference = Date(timeIntervalSince1970: 1_704_110_400)
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: reference) ?? reference
    }

    private func reminderBinding(_ keyPath: WritableKeyPath<FastingState, Bool>) -> Binding<Bool> {
        Binding(get: { store.state[keyPath: keyPath] }, set: { enabled in
            guard enabled else {
                store.state[keyPath: keyPath] = false
                return
            }
            checkingPermission = true
            Task {
                let allowed = await ReminderScheduler.requestPermission()
                if allowed && store.state.isEnabled { store.state[keyPath: keyPath] = true }
                permissionUnavailable = !allowed
                checkingPermission = false
            }
        })
    }
}
