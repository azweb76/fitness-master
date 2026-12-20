import SwiftUI

struct RemainingProgramActions: View {
    @EnvironmentObject private var app: AppModel
    let session: ProgramSession

    var body: some View {
        VStack(spacing: DesignTokens.spaceSM) {
            Text("Your completed sets are saved. The remaining exercises stay on your plan.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Finish remaining exercises") { app.finishRemainingExercises(in: session) }
                .buttonStyle(.borderedProminent)
            MarkProgramCompleteButton(sessionID: session.id)
        }
    }
}

struct MarkProgramCompleteButton: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var confirming = false
    let sessionID: UUID

    var body: some View {
        Button("Mark session complete") { confirming = true }
            .buttonStyle(.bordered)
            .confirmationDialog("Mark this session complete?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Mark session complete") { training.markProgramSessionComplete(sessionID) }
            } message: {
                Text("Your plan will move to the next session. Only the exercises you logged count toward your workout history.")
            }
    }
}
