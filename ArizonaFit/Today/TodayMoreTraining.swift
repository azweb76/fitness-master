import SwiftUI

struct TodayMoreTraining: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        List {
            if training.data.programBenchmark != nil {
                Section {
                    NavigationLink {
                        SoreSpotsView()
                    } label: {
                        Label("Sore spots", systemImage: "bandage")
                    }
                    if !training.hasBenchmark || needsRetest {
                        Button("Take the benchmark", systemImage: "flag.checkered") { app.startBenchmark() }
                    }
                }
            }

            Section {
                NavigationLink {
                    ChallengesListView()
                } label: {
                    Label("Challenges", systemImage: "trophy")
                }
                ForEach(training.activeChallenges, id: \.challenge.id) { progress in
                    ChallengeTodayCard(progress: progress) {
                        if let day = progress.nextDay { app.start(progress.challenge, day: day) }
                    }
                }
            }

            Section {
                if let focus = app.focusSuggestion() {
                    NavigationLink {
                        SessionDetailView(plan: focus.plan, isDone: false) { app.start(quick: focus.plan, skipPreview: true) }
                    } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text("Focus session")
                                Text(LocalizedStringKey(focus.area.title)).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "scope")
                        }
                    }
                }
                NavigationLink {
                    SessionDetailView(plan: QuickWorkouts.deskReset, isDone: false) {
                        app.start(quick: QuickWorkouts.deskReset, skipPreview: true, source: .builtIn(.deskReset))
                    }
                } label: {
                    Label("5-minute desk reset", systemImage: "figure.stand")
                }
            }
        }
        .navigationTitle("More training")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var needsRetest: Bool {
        guard case .due = RetestSchedule.status(lastBenchmark: training.data.latestBenchmark?.date, now: Date()) else { return false }
        return training.data.program.flatMap { training.log.nextSession(in: $0) }?.session.kind != .benchmark
    }
}
