import SwiftUI

struct TrainView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @State private var creatingWorkout = false

    var body: some View {
        NavigationStack {
            List {
                programSections

                Section {
                    ForEach(training.data.customWorkouts) { workout in
                        NavigationLink {
                            CustomWorkoutDetailView(workout: workout)
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(workout.name)
                                Text(SessionText.outline(workout.plan)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    Button("New workout", systemImage: "plus") { creatingWorkout = true }
                } header: {
                    Text("Your workouts")
                } footer: {
                    if training.data.customWorkouts.isEmpty {
                        Text("Build your own from the exercise library. It counts toward your goal and streak.")
                    }
                }

                HIITClassSection()

                ZoneTwoSection()

                Section {
                    ForEach(Array(IntervalWorkouts.presets(equipment: training.profile.equipment).enumerated()), id: \.offset) { _, plan in
                        NavigationLink {
                            SessionDetailView(plan: plan, isDone: false) { app.start(quick: plan, skipPreview: true) }
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(plan.title)
                                Text(SessionText.outline(plan)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    ForEach(IntervalSpec.Format.allCases) { format in
                        NavigationLink {
                            IntervalBuilderView(format: format)
                        } label: {
                            Label("Build your own \(format.title)", systemImage: format.symbol)
                        }
                    }
                } header: {
                    Text("Interval timers")
                } footer: {
                    Text("EMOM, AMRAP and Tabata with a big timer. With Arizona Fit open on your Apple Watch, your wrist taps at each change.")
                }

                Section("Quick workouts") {
                    ForEach(Array(QuickWorkouts.all(equipment: training.profile.equipment).enumerated()), id: \.offset) { _, plan in
                        NavigationLink {
                            SessionDetailView(plan: plan, isDone: false) { app.start(quick: plan, skipPreview: true) }
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(plan.title)
                                Text(SessionText.outline(plan)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }

                Section {
                    ForEach(Array(QuickWorkouts.recovery().enumerated()), id: \.offset) { _, plan in
                        NavigationLink {
                            SessionDetailView(plan: plan, isDone: false) { app.start(quick: plan, skipPreview: true) }
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(plan.title)
                                Text(SessionText.outline(plan)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                } header: {
                    Text("Desk reset & flexibility")
                } footer: {
                    Text("Short routines to undo sitting and loosen up. No equipment; the desk ones need no floor.")
                }

                Section("Library") {
                    NavigationLink {
                        ChallengesListView()
                    } label: {
                        Label("Challenges", systemImage: "trophy")
                    }
                    NavigationLink {
                        ExerciseLibraryView(library: .bundled)
                    } label: {
                        Label("Exercises", systemImage: "list.bullet.rectangle")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Train")
            .sheet(isPresented: $creatingWorkout) { CustomWorkoutEditor() }
        }
    }

    @ViewBuilder
    private var programSections: some View {
        if let program = training.data.program {
            let log = training.log
            let done = log.completedSessionIDs
            let currentWeek = log.nextSession(in: program)?.week
            ForEach(program.weeks, id: \.number) { week in
                Section {
                    ForEach(week.sessions) { session in
                        let partial = session.kind != .benchmark && log.programStatus(for: session.id) == .partial
                        NavigationLink {
                            SessionDetailView(plan: log.prescription(for: session).plan, isDone: done.contains(session.id),
                                              isPartial: partial) {
                                app.start(session, skipPreview: true)
                            }
                        } label: {
                            HStack {
                                Label(session.kind.title, systemImage: session.kind.symbol)
                                    .symbolRenderingMode(.hierarchical)
                                Spacer()
                                if done.contains(session.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(DesignTokens.complete)
                                        .accessibilityLabel("Done")
                                } else if partial {
                                    Text("Partial").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("\(program.title) · Week \(week.number)")
                        if week.isDeload { Text("· lighter week") }
                        Spacer()
                        if week.number == currentWeek { Text("Current").foregroundStyle(DesignTokens.accent) }
                    }
                }
            }
        } else {
            Section {
                VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                    Text("No plan yet").font(.headline)
                    Text("Take the benchmark to build your four-week plan.")
                        .foregroundStyle(.secondary)
                    Button("Take the benchmark") { app.startBenchmark() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, DesignTokens.spaceXS)
            }
        }
    }
}

/// A session's exercises with a Start button.
struct SessionDetailView: View {
    let plan: WorkoutPlan
    let isDone: Bool
    var isPartial = false
    let onStart: () -> Void

    var library: ExerciseLibrary = .bundled

    var body: some View {
        List {
            Section {
                if let purpose = QuickWorkouts.purpose(of: plan.title) {
                    Text(purpose).foregroundStyle(.secondary)
                }
                if let interval = plan.interval {
                    LabeledContent("Format", value: String(localized: String.LocalizationValue(interval.format.subtitle)))
                }
                LabeledContent("Estimated time", value: "\(Int((WorkoutEstimate.seconds(for: plan) / 60).rounded())) min")
                if plan.interval?.format != .amrap {
                    LabeledContent("Sets", value: "\(plan.totalSets)")
                }
                if isDone {
                    Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(DesignTokens.complete)
                }
            }
            ForEach([WorkoutSection.warmUp, .main, .coolDown], id: \.self) { section in
                let blocks = plan.blocks.filter { $0.section == section }
                if !blocks.isEmpty {
                    Section(section.title) {
                        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                            let exercise = library.exercise(id: block.exerciseID)
                            NavigationLink {
                                if let exercise { ExerciseDetailView(exercise: exercise) }
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                        Text(exercise?.name ?? block.exerciseID)
                                        Text(plan.interval != nil
                                             ? PlanText.sets(block, format: plan.interval?.format)
                                             : block.supersetGroup.map { "Superset \($0) · " + PlanText.sets(block) } ?? PlanText.sets(block))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: exercise?.symbol ?? "figure.mixed.cardio")
                                        .symbolRenderingMode(.hierarchical)
                                        .foregroundStyle(DesignTokens.accent)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(plan.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button(action: onStart) {
                Text(isPartial ? "Finish remaining exercises" : isDone ? "Do it again" : "Start")
                    .font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
    }
}
