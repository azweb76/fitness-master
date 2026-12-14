import SwiftUI
import AppIntents

struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    @State private var confirmRebuild = false
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Daily goal", selection: $app.dailyGoalMinutes) {
                        ForEach(AppModel.goalOptions, id: \.self) { Text("\($0) min").tag($0) }
                    }
                    Stepper(value: Binding(get: { training.profile.daysPerWeek },
                                           set: { value in training.updateProfile { $0.daysPerWeek = value } }),
                            in: 3...6) {
                        LabeledContent("Days per week", value: "\(training.profile.daysPerWeek)")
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
                        .disabled(!training.hasBenchmark)
                    Button("Retake the benchmark") { app.startBenchmark() }
                } header: {
                    Text("Plan")
                } footer: {
                    Text("Rebuilding starts the four-week block again at week 1 from your latest benchmark. Your history is kept.")
                }

                Section {
                    if !health.isAvailable {
                        Text("Health isn't available on this device.").foregroundStyle(.secondary)
                    } else if health.hasRequestedAccess {
                        Label("Connected", systemImage: "heart.fill").foregroundStyle(DesignTokens.missed)
                        Text("Change what FitnessMaster can read or write in the Health app → Sharing → Apps.")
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

                Section {
                    SiriTipView(intent: LogExerciseIntent())
                    Text("Try “Log push-ups in FitnessMaster” or “Log a plank in FitnessMaster”. Siri asks for reps or seconds, and the log counts toward your goal and streak.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Siri")
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                    NavigationLink("Privacy") { PrivacyView() }
                }

                #if DEBUG
                Section("Developer") {
                    Button("Reset all data", role: .destructive) { confirmReset = true }
                }
                #endif
            }
            .navigationTitle("Settings")
            .confirmationDialog("Rebuild your plan?", isPresented: $confirmRebuild, titleVisibility: .visible) {
                Button("Rebuild") { training.rebuildProgram(goalMinutes: app.dailyGoalMinutes) }
            }
            .confirmationDialog("Erase all FitnessMaster data?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Erase", role: .destructive) { training.resetAll() }
            }
        }
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section {
                Text("FitnessMaster has no account and collects no data. Your benchmarks, plan and workouts are stored only on this device.")
                Text("If you connect Apple Health, FitnessMaster reads steps, resting heart rate and workouts recorded by other apps to show on Today and Progress and count toward your goal, and saves finished workouts to Health. Health data is never sent anywhere.")
            }
        }
        .navigationTitle("Privacy")
    }
}
