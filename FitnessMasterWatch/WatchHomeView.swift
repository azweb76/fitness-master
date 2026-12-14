import SwiftUI

/// The next session from the phone's plan, then quick workouts.
struct WatchHomeView: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        NavigationStack {
            List {
                if model.context == nil {
                    Text("Open Fitness Master on your iPhone to send your plan here.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let next = model.context?.next {
                    Section("Up next") { row(next) }
                }
                if let quick = model.context?.quick, !quick.isEmpty {
                    Section("Quick workouts") {
                        ForEach(quick) { row($0) }
                    }
                }
            }
            .navigationTitle("Fitness Master")
        }
        .fullScreenCover(item: $model.active) { option in
            WatchWorkoutView(option: option, units: model.units) { workout in
                if let workout { model.send(workout) }
                model.active = nil
            }
        }
    }

    private func row(_ option: WatchWorkoutOption) -> some View {
        Button { model.active = option } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(option.title).font(.headline)
                Text(option.detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
