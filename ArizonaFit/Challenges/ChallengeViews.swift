import SwiftUI

/// Today card for a challenge in progress.
struct ChallengeTodayCard: View {
    @EnvironmentObject private var app: AppModel
    let progress: ChallengeProgress
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                Text("CHALLENGE · DAY \(progress.calendarDay) OF \(progress.challenge.days.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int((progress.fractionComplete * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Label(progress.challenge.title, systemImage: progress.challenge.symbol)
                .font(.headline)
                .symbolRenderingMode(.hierarchical)
            ProgressView(value: progress.fractionComplete)
            if progress.isRestDayToday && progress.daysBehind == 0 {
                Text("Rest day. Back at it tomorrow.").font(.subheadline).foregroundStyle(.secondary)
            } else if let next = progress.nextDay {
                Text(ChallengeText.describe(next) + (progress.daysBehind > 1 ? " · \(progress.daysBehind) days to catch up" : ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Do day \(next.number)", action: onStart)
                    .buttonStyle(.bordered)
                    .labeledForMovement(app.movementFlags(for: progress.challenge, day: next))
            }
        }
        .fmCard()
    }
}

struct ChallengesListView: View {
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        List {
            ForEach(ChallengeCatalog.all) { challenge in
                NavigationLink {
                    ChallengeDetailView(challenge: challenge)
                } label: {
                    HStack {
                        Label {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(challenge.title)
                                Text(challenge.summary).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: challenge.symbol)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(DesignTokens.accent)
                        }
                        Spacer()
                        if let progress = training.progress(for: challenge) {
                            Text(progress.isComplete ? "Done" : "\(Int((progress.fractionComplete * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(progress.isComplete ? DesignTokens.complete : .secondary)
                        }
                    }
                }
                .labeledForMovement(challenge.trainingDays.reduce(into: MovementFlags()) { flags, day in
                    flags.formUnion(training.profile.movementFlags(for: challenge.plan(for: day)))
                })
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Challenges")
    }
}

struct ChallengeDetailView: View {
    let challenge: Challenge

    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @State private var confirmLeave = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        let progress = training.progress(for: challenge)
        List {
            Section {
                Text(challenge.summary).foregroundStyle(.secondary)
                if !challenge.helps.isEmpty {
                    Label(challenge.helps, systemImage: "lightbulb")
                        .font(.subheadline)
                }
                if let progress {
                    LabeledContent("Day", value: "\(progress.calendarDay) of \(challenge.days.count)")
                    LabeledContent("Done", value: "\(progress.completedDays.count) of \(challenge.trainingDays.count)")
                }
            }
            Section("30 days") {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(challenge.days, id: \.number) { day in
                        DayCell(day: day,
                                isDone: progress?.completedDays.contains(day.number) == true,
                                isToday: progress?.calendarDay == day.number)
                    }
                }
                .padding(.vertical, DesignTokens.spaceXS)
            }
            if let next = progress?.nextDay {
                Section("Next") {
                    LabeledContent("Day \(next.number)", value: ChallengeText.describe(next))
                        .labeledForMovement(app.movementFlags(for: challenge, day: next))
                }
            }
            // Every exercise in the (next) day, each opening its details.
            let shownDay = progress?.nextDay ?? challenge.trainingDays.first
            if let shownDay {
                let prepared = app.previewPrescription(for: challenge.plan(for: shownDay))
                MovementSubstitutionSections(prescription: prepared)
                Section(progress == nil ? "Exercises" : "Day \(shownDay.number) exercises") {
                    ForEach(Array(prepared.plan.blocks.enumerated()), id: \.offset) { _, block in
                        let exercise = ExerciseLibrary.bundled.exercise(id: block.exerciseID)
                        ExerciseLink(exerciseID: block.exerciseID) {
                            Label {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    Text(exercise?.name ?? block.exerciseID)
                                    Text(PlanText.sets(block)).font(.caption).foregroundStyle(.secondary)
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
            if progress != nil {
                Section {
                    Button("Leave challenge", role: .destructive) { confirmLeave = true }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(challenge.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Group {
                if let progress {
                    if let next = progress.nextDay {
                        Button {
                            app.start(challenge, day: next)
                        } label: {
                            Text("Do day \(next.number)").font(.headline).frame(maxWidth: .infinity)
                        }

                    } else {
                        Button {
                            training.join(challenge)
                        } label: {
                            Text("Start again").font(.headline).frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    Button {
                        training.join(challenge)
                    } label: {
                        Text("Start challenge").font(.headline).frame(maxWidth: .infinity)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
        .confirmationDialog("Leave \(challenge.title)?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) { training.leave(challenge) }
        } message: {
            Text("Your workouts stay in your history.")
        }
    }
}

private struct DayCell: View {
    let day: ChallengeDay
    let isDone: Bool
    let isToday: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isDone ? DesignTokens.complete.opacity(0.25) : Color.secondary.opacity(0.12))
            if isDone {
                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(DesignTokens.complete)
            } else if day.isRest {
                Image(systemName: "moon.zzz").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("\(day.number)").font(.caption2.monospacedDigit())
            }
        }
        .frame(height: 32)
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(DesignTokens.accent, lineWidth: 2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Day \(day.number)\(day.isRest ? ", rest" : "")\(isDone ? ", done" : "")")
    }
}

enum ChallengeText {
    static func describe(_ day: ChallengeDay) -> String {
        if day.isRest { return "Rest" }
        if let blocks = day.blocks {
            let minutes = Int((WorkoutEstimate.seconds(for: WorkoutPlan(title: "", blocks: blocks)) / 60).rounded())
            return "\(Plural.count(blocks.count, "exercise")) · about \(minutes) min"
        }
        let target = ActiveWorkoutView.describe(day.target)
        return day.sets > 1 ? "\(day.sets) × \(target)" : target
    }
}
