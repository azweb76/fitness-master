import SwiftUI
import AppIntents

struct SettingsView: View {
    @State private var showingFeedback = false
    @State private var showingTour = false
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @EnvironmentObject private var cloud: CloudSyncService
    @EnvironmentObject private var household: HouseholdStore

    @State private var confirmRebuild = false
    @State private var notificationsDenied = false
    @State private var testReminderSent = false
    @State private var confirmReset = false
    @AppStorage(SpokenCoach.enabledKey) private var spokenCoach = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        HouseholdView()
                    } label: {
                        LabeledContent("People", value: household.hasOthers ? household.active.name : String(localized: "Just you"))
                    }
                } footer: {
                    Text("Add family members who share this device. Each person has their own plan.")
                }

                Section {
                    NavigationLink {
                        TrainingGoalView()
                    } label: {
                        LabeledContent("Training goal", value: training.profile.goal.title)
                    }
                    Picker("Daily goal", selection: $app.dailyGoalMinutes) {
                        ForEach(AppModel.goalOptions, id: \.self) { Text("\($0) min").tag($0) }
                    }
                    if let schedule = training.data.activeSchedule {
                        NavigationLink {
                            TrainingCalendarView()
                        } label: {
                            LabeledContent("Days per week", value: schedule.weekdays.count.formatted())
                        }
                    } else {
                        Stepper(value: Binding(get: { training.profile.daysPerWeek },
                                               set: { value in training.updateProfile { $0.daysPerWeek = value } }),
                                in: 3...6) {
                            LabeledContent("Days per week", value: "\(training.profile.daysPerWeek)")
                        }
                    }
                    Toggle("I train at a gym", isOn: Binding(
                        get: { training.profile.equipment.contains(.gym) },
                        set: { gym in
                            training.updateProfile {
                                if gym { $0.equipment.formUnion([.gym, .dumbbells]) } else { $0.equipment.remove(.gym) }
                            }
                        }))
                    Toggle("I have dumbbells", isOn: Binding(
                        get: { training.profile.equipment.contains(.dumbbells) },
                        set: { has in
                            training.updateProfile {
                                if has { $0.equipment.insert(.dumbbells) } else { $0.equipment.remove(.dumbbells) }
                            }
                        }))
                    if !training.profile.equipment.contains(.gym) {
                        NavigationLink {
                            EquipmentSettingsView()
                        } label: {
                            LabeledContent("Other equipment", value: otherEquipmentSummary)
                        }
                    }
                    Picker("Units", selection: Binding(get: { training.profile.units },
                                                       set: { value in training.updateProfile { $0.units = value } })) {
                        Text("lb · mi").tag(UnitSystem.imperial)
                        Text("kg · km").tag(UnitSystem.metric)
                    }
                } header: {
                    Text("Training")
                } footer: {
                    Text("Changes apply to your next plan. Rebuild to apply them now.")
                }

                Section {
                    Button("Rebuild my plan") { confirmRebuild = true }
                        .disabled(training.data.programBenchmark == nil)
                    Button {
                        app.startBenchmark()
                    } label: {
                        Text(training.hasBenchmark ? "Retake the benchmark" : "Take the benchmark")
                    }
                    NavigationLink("Find my weights") { WeightFinderListView() }
                    NavigationLink {
                        SoreSpotsView()
                    } label: {
                        LabeledContent("Sore spots", value: training.profile.soreSpots.isEmpty
                                       ? String(localized: "None") : SoreSpot.list(training.profile.soreSpots))
                    }
                } header: {
                    Text("Plan")
                } footer: {
                    if training.hasBenchmark {
                        Text("Rebuilding starts the four-week block again at week 1 from your latest benchmark. Your history is kept.")
                    } else if training.data.benchmarkEstimate != nil {
                        Text("Rebuilding starts the four-week block again at week 1 using your starting estimates. Your history is kept.")
                    }
                }

                Section {
                    LowImpactToggle()
                } footer: {
                    Text("No jumping or running in HIIT classes, your plan, quick workouts and your own workouts: jumping jacks become step jacks, burpees step back, runs become brisk walks.")
                }

                if training.allowsOwnerServices {
                    Section {
                        if !health.isAvailable {
                            Text("Health isn't available on this device.").foregroundStyle(.secondary)
                        } else if health.hasRequestedAccess {
                            Label("Connected", systemImage: "heart.fill").foregroundStyle(DesignTokens.missed)
                            Text("Change what Arizona Fit can read or write in the Health app → Sharing → Apps.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            Button("Connect Apple Health") { Task { await health.requestAccess() } }
                        }
                    } header: {
                        Text("Apple Health")
                    } footer: {
                        Text("Reads steps, resting heart rate and workouts from other apps (like Workout on iPhone or Apple Watch), which count toward your goal and streak. Saves finished workouts.")
                    }

                    HeartRateSettingsSection(heartRate: app.heartRate, health: health)
                    MaxHeartRateSection(health: health)
                }

                HeatSettingsSection(heat: app.heat)

                Section {
                    Toggle("Spoken coach", isOn: $spokenCoach)
                } header: {
                    Text("Workouts")
                } footer: {
                    Text("Says each exercise and target, counts down timed sets and rests, and calls out the last reps when Apple Watch counts them. Music gets quieter while it speaks. The speaker button in a workout turns it on or off too.")
                }

                Section {
                    Toggle("Daily reminder", isOn: Binding(
                        get: { training.profile.reminder.isEnabled },
                        set: { on in setReminder(on) }))
                    if training.profile.reminder.isEnabled {
                        DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                    Button(testReminderSent ? "Test sent. It arrives in 5 seconds." : "Send a test notification") {
                        Task {
                            let ok = await ReminderScheduler.sendTest(body: String(localized: "Notifications are working."))
                            notificationsDenied = !ok
                            testReminderSent = ok
                        }
                    }
                    .disabled(testReminderSent)
                } header: {
                    Text("Reminder")
                } footer: {
                    if notificationsDenied {
                        Text("Notifications are off for Arizona Fit. Turn them on in the Settings app → Notifications.")
                    } else {
                        Text("One gentle nudge a day with your next workout.")
                    }
                }

                Section {
                    Toggle("Desk breaks", isOn: Binding(
                        get: { training.profile.deskBreaks.isEnabled },
                        set: { on in setDeskBreaks(on) }))
                    if training.profile.deskBreaks.isEnabled {
                        Picker("Every", selection: Binding(
                            get: { training.profile.deskBreaks.intervalMinutes },
                            set: { value in updateDeskBreaks { $0.intervalMinutes = value } })) {
                            ForEach(DeskBreakSettings.intervalOptions, id: \.self) { minutes in
                                Text(minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min").tag(minutes)
                            }
                        }
                        Picker("From", selection: Binding(
                            get: { training.profile.deskBreaks.startHour },
                            set: { value in updateDeskBreaks { $0.startHour = min(value, $0.endHour - 1) } })) {
                            ForEach(5...12, id: \.self) { Text(Self.hourText($0)).tag($0) }
                        }
                        Picker("Until", selection: Binding(
                            get: { training.profile.deskBreaks.endHour },
                            set: { value in updateDeskBreaks { $0.endHour = max(value, $0.startHour + 1) } })) {
                            ForEach(13...22, id: \.self) { Text(Self.hourText($0)).tag($0) }
                        }
                    }
                } footer: {
                    if notificationsDenied {
                        Text("Notifications are off for Arizona Fit. Turn them on in the Settings app → Notifications.")
                    } else {
                        Text("Weekday nudges to stand up and do the 5-minute desk reset.")
                    }
                }

                if training.allowsOwnerServices && CloudSyncService.isAvailable {
                    Section {
                        Toggle("Sync with iCloud", isOn: $cloud.isEnabled)
                        if cloud.isEnabled {
                            LabeledContent("Status", value: cloud.status.text)
                            Button("Sync now") { Task { await cloud.sync() } }
                                .disabled(cloud.status == .syncing)
                        }
                    } header: {
                        Text("iCloud")
                    } footer: {
                        Text("Keeps your plan, benchmarks and workouts the same on your iPhone and iPad, using your private iCloud storage.")
                    }
                }

                Section {
                    SiriTipView(intent: LogExerciseIntent())
                    SiriTipView(intent: StartWorkoutIntent())
                    Text("Try “Start today's workout in Arizona Fit” to jump into your next session, or “Log push-ups in Arizona Fit” and “Log a plank in Arizona Fit” to log without opening the app. Logs count toward your goal and streak.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Siri")
                }

                DataExportSection()

                Section {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                    NavigationLink("Privacy") { PrivacyView() }
                    Button("Send feedback") { showingFeedback = true }
                    Button("Take the tour") { showingTour = true }
                } header: {
                    Text("About")
                } footer: {
                    Text("You can also shake your iPhone anywhere in the app to send feedback.")
                }

                #if DEBUG
                Section("Developer") {
                    Button("Reset all data", role: .destructive) { confirmReset = true }
                }
                #endif
            }
            .navigationTitle("Settings")
            .task { notificationsDenied = await ReminderScheduler.isDenied() }
            .sheet(isPresented: $showingFeedback) { FeedbackView() }
            .fullScreenCover(isPresented: $showingTour) { AppTourView { showingTour = false } }
            .confirmationDialog("Rebuild your plan?", isPresented: $confirmRebuild, titleVisibility: .visible) {
                Button("Rebuild") { training.rebuildProgram(goalMinutes: app.dailyGoalMinutes) }
            }
            .confirmationDialog("Erase all Arizona Fit data?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Erase", role: .destructive) { training.resetAll() }
            }
        }
    }
}

extension SettingsView {
    private var otherEquipmentSummary: String {
        training.profile.defaultEquipmentLocation.displayName
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                let reminder = training.profile.reminder
                return Calendar.current.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                training.updateProfile {
                    $0.reminder.hour = parts.hour ?? 7
                    $0.reminder.minute = parts.minute ?? 0
                }
                Task { await app.refreshReminder() }
            })
    }

    private func setDeskBreaks(_ on: Bool) {
        Task {
            if on {
                let allowed = await ReminderScheduler.requestPermission()
                notificationsDenied = !allowed
                guard allowed else { return }
            }
            updateDeskBreaks { $0.isEnabled = on }
        }
    }

    private func updateDeskBreaks(_ change: @escaping (inout DeskBreakSettings) -> Void) {
        training.updateProfile { change(&$0.deskBreaks) }
        Task { await ReminderScheduler.applyDeskBreaks(training.profile.deskBreaks) }
    }

    static func hourText(_ hour: Int) -> String {
        var components = DateComponents()
        components.hour = hour
        let date = Calendar.current.date(from: components) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func setReminder(_ on: Bool) {
        Task {
            if on {
                let allowed = await ReminderScheduler.requestPermission()
                notificationsDenied = !allowed
                guard allowed else { return }
            }
            training.updateProfile { $0.reminder.isEnabled = on }
            await app.refreshReminder()
        }
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section {
                Text("Arizona Fit has no account and collects no data. Your benchmarks, plan and workouts are stored on this device, and in your own private iCloud storage if you turn on iCloud sync. Arizona Fit can't see your iCloud data; only your devices signed in to your Apple Account can.")
                Text("If you connect Apple Health, Arizona Fit reads steps, resting heart rate and workouts recorded by other apps to show on Today and Progress and count toward your goal, and saves finished workouts to Health. Health data is never sent anywhere.")
            }
        }
        .navigationTitle("Privacy")
    }
}
