import SwiftUI

/// Asks before a workout ends early.
struct EndWorkoutSheet: View {
    let onSave: () -> Void
    let onDiscard: () -> Void
    let onKeepGoing: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.spaceMD) {
                Text("End workout?").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("Sets you've finished are saved. Discarding throws this workout away.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button(action: onSave) { label("End and save") }
                    .buttonStyle(.borderedProminent)
                Button(action: onKeepGoing) { label("Keep going") }
                    .buttonStyle(.bordered)
                Button(role: .destructive, action: onDiscard) { label("Discard workout") }
                    .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .multilineTextAlignment(.center)
            .padding(DesignTokens.spaceLG)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .presentationDetents([.medium, .large])
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.headline).frame(maxWidth: .infinity)
    }
}
