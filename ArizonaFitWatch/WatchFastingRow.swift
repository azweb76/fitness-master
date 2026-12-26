import SwiftUI

struct WatchFastingRow: View {
    let snapshot: WatchFastingSnapshot
    @EnvironmentObject private var model: WatchModel
    @State private var confirmingEnd = false
    @State private var endRevision = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TimelineView(.everyMinute) { context in
                let now = max(Date(), context.date)
                VStack(alignment: .leading, spacing: 6) {
                    if let progress = snapshot.activeProgress(at: now), let goal = snapshot.goalDate,
                       let start = snapshot.startedAt {
                        LabeledContent("Elapsed") {
                            Text(start, style: .timer).monospacedDigit()
                        }
                        ProgressView(value: progress) {
                            if goal > now {
                                Text("Goal at \(goal, style: .time)")
                            } else {
                                Text("Duration goal reached")
                            }
                        }
                    }
                    let count = snapshot.completedCount(at: now)
                    ProgressView(value: Double(min(count, snapshot.weeklyGoal)), total: Double(snapshot.weeklyGoal)) {
                        Text("\(count) of \(snapshot.weeklyGoal) this week")
                    }
                    .tint(.green)
                }
                .font(.footnote)
            }
            if model.fastingRequestPending {
                ProgressView("Updating fasting")
            } else {
                if snapshot.startedAt == nil {
                    Button("Start fast") { model.changeFast(.start, revision: snapshot.revision) }
                        .disabled(!model.phoneReachable)
                } else {
                    Button("End fast") {
                        endRevision = snapshot.revision
                        confirmingEnd = true
                    }
                    .disabled(!model.phoneReachable)
                }
            }
            if let error = model.fastingRequestError {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            } else if !model.phoneReachable {
                Text("Connect to iPhone to start or end a fast.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.bordered)
        .confirmationDialog("End this fast?", isPresented: $confirmingEnd) {
            Button("End and log fast") { model.changeFast(.end, revision: endRevision) }
            Button("Discard fast", role: .destructive) { model.changeFast(.cancel, revision: endRevision) }
            Button("Keep fasting", role: .cancel) {}
        }
    }
}
