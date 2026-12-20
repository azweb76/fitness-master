import SwiftUI

struct TrainingRecoveryView: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var confirmingRestore = false

    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.spaceMD) {
                HStack {
                    Spacer()
                    PersonSwitcher()
                }
                Image(systemName: "externaldrive.badge.exclamationmark").font(.largeTitle)
                    .accessibilityHidden(true)
                Text("Couldn’t open training data").font(.title2.bold())
                Text("Your existing files are protected. Try opening your training data again, or restore an available backup.")
                if let error = training.loadError {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                }
                if let date = training.backupDate {
                    Text("Backup from \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.subheadline)
                    Button("Restore backup") { confirmingRestore = true }
                        .buttonStyle(.bordered)
                } else {
                    Text("No compatible backup is available to restore.").font(.subheadline)
                }
                Button("Try again") { training.retryLoad() }.buttonStyle(.borderedProminent)
                if training.isRestoring { ProgressView("Restoring training data…") }
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: 550)
            .frame(maxWidth: .infinity)
        }
        .disabled(training.isRestoring)
        .confirmationDialog("Restore this backup?", isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("Restore backup") { training.restoreBackup() }
        } message: {
            Text("Changes made after this backup may be missing. The original file is kept for recovery.")
        }
    }
}

extension View {
    func trainingSaveAlert(_ store: TrainingStore, enabled: Bool = true,
                           discardWorkout: (() -> Void)? = nil) -> some View {
        alert("Couldn’t save training data", isPresented: Binding(
            get: { enabled && store.saveError != nil }, set: { if !$0 { store.saveError = nil } })) {
                if let discardWorkout {
                    Button("Keep workout", role: .cancel) { store.saveError = nil }
                    Button("Discard unsaved workout", role: .destructive) {
                        store.saveError = nil
                        discardWorkout()
                    }
                } else {
                    Button("OK") { store.saveError = nil }
                }
            } message: {
                if let error = store.saveError { Text(error) }
                if discardWorkout != nil { Text("Tap Done again to retry saving your workout.") }
            }
    }
}
