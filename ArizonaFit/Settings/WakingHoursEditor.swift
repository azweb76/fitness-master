import SwiftUI

struct WakingHoursEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WakingHours.storageKey) private var savedHours = 0
    @State private var wake: Date
    @State private var bed: Date

    init() {
        let saved = WakingHours(rawValue: UserDefaults.standard.integer(forKey: WakingHours.storageKey))
        _wake = State(initialValue: Self.editorTime(saved?.wakeMinute ?? WakingHours.suggestedWakeMinute))
        _bed = State(initialValue: Self.editorTime(saved?.bedMinute ?? WakingHours.suggestedBedMinute))
    }

    var body: some View {
        Form {
            Section {
                DatePicker("Wake time", selection: $wake, displayedComponents: .hourAndMinute)
                DatePicker("Bedtime", selection: $bed, displayedComponents: .hourAndMinute)
            } footer: {
                if hours == nil {
                    Text("Choose different wake and bed times.")
                } else {
                    Text("The expected water goal rises from wake time to bedtime. Water logged after midnight stays with the previous waking day until your next wake time.")
                }
            }
            if savedHours != 0 {
                Button("Clear waking hours", role: .destructive) {
                    savedHours = 0
                    dismiss()
                }
            }
        }
        .navigationTitle("Waking hours")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard let hours else { return }
                    savedHours = hours.rawValue
                    dismiss()
                }
                .disabled(hours == nil)
            }
        }
    }

    private var hours: WakingHours? {
        WakingHours(wakeMinute: minuteOfDay(wake), bedMinute: minuteOfDay(bed))
    }

    private func minuteOfDay(_ time: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func editorTime(_ minute: Int) -> Date {
        // Keep time-only pickers on a fixed date so they offer every wall-clock hour.
        let reference = Date(timeIntervalSince1970: 1_704_110_400)
        return Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: reference) ?? reference
    }
}
