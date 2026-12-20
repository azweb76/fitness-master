import SwiftUI

struct WorkoutRecoveryView: View {
    @EnvironmentObject private var app: AppModel
    @State private var confirmDiscard = false

    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.spaceMD) {
                HStack {
                    Spacer()
                    PersonSwitcher()
                }
                Image(systemName: "arrow.clockwise.circle").font(.largeTitle)
                    .accessibilityHidden(true)
                switch app.workoutRecovery {
                case .available(let checkpoint):
                    Text(checkpoint.engine.isFinished ? "Save your finished workout" : "Resume your workout?")
                        .font(.title2.bold())
                    Text(checkpoint.engine.plan.title).font(.headline)
                    Text("Sets completed: \(checkpoint.completedSets)")
                    Text("Recorded time: \(ActiveWorkoutView.clock(checkpoint.engine.activeSeconds(at: checkpoint.savedAt)))")
                    Button(checkpoint.engine.isFinished ? "Save workout" : "Resume workout") { app.resumeWorkout() }
                        .buttonStyle(.borderedProminent)
                    if !checkpoint.engine.isFinished, checkpoint.completedSets > 0 {
                        Button("Save completed sets") { app.resumeWorkout(saveCompletedSets: true) }
                            .buttonStyle(.bordered)
                    }
                case .unreadable:
                    Text("Couldn’t open the saved workout").font(.title2.bold())
                    Text("Try opening the workout again, or discard it to start a new one.")
                        .foregroundStyle(.secondary)
                    Button("Try again") { app.refreshWorkoutRecovery() }
                        .buttonStyle(.borderedProminent)
                case .none:
                    EmptyView()
                }
                Button("Discard workout", role: .destructive) { confirmDiscard = true }
                    .buttonStyle(.bordered)
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: 550)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard workout", role: .destructive) { app.discardWorkout() }
        } message: {
            Text("This removes the saved session. Workouts already in your history are kept.")
        }
    }
}
