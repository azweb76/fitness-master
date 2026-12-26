import SwiftUI

/// Train: steady Zone 2 cardio at the length and activity you like, with this week's Zone 2 minutes.
struct ZoneTwoSection: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @AppStorage("zoneTwoMinutes") private var minutes = 45
    @AppStorage("zoneTwoActivity") private var activity = ExerciseLibrary.ID.briskWalk
    @AppStorage("zoneTwoWeeklyGoal") private var weeklyGoal = ZoneTwo.defaultWeeklyGoalMinutes
    private let library = ExerciseLibrary.bundled

    var body: some View {
        let activities = ZoneTwo.activities(equipment: training.profile.equipment)
        let preferred = activity == OutdoorCardio.treadmill ? OutdoorCardio.treadmillWalk : activity
        let chosen = activities.contains(preferred) ? preferred : (activities.first ?? ExerciseLibrary.ID.briskWalk)
        let done = ZoneTwo.minutesThisWeek(training.data.workouts, now: Date())
        let range = HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: app.workoutMaxHeartRate)
        Section {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                HStack {
                    Text("This week")
                    Spacer()
                    Menu {
                        Picker("Weekly goal", selection: $weeklyGoal) {
                            ForEach(ZoneTwo.weeklyGoalOptions, id: \.self) { Text("\($0) min").tag($0) }
                        }
                    } label: {
                        Text("\(done) of \(weeklyGoal) min").monospacedDigit()
                    }
                }
                ProgressView(value: Double(min(done, weeklyGoal)), total: Double(max(weeklyGoal, 1)))
                    .tint(done >= weeklyGoal ? DesignTokens.accent : .blue)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Zone 2 this week: \(done) of \(weeklyGoal) minutes")

            if let range {
                LabeledContent("Your Zone 2", value: "\(range.low)–\(range.high) bpm")
            } else if training.allowsOwnerServices {
                Text("Add your birthday in Apple Health, or your max heart rate in Settings > Heart rate, to see your Zone 2.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if training.allowsOwnerServices {
                ZoneTwoHeartRateNote(heartRate: app.heartRate)
            }

            Picker("Length", selection: $minutes) {
                ForEach(ZoneTwo.lengths, id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Activity", selection: Binding(get: { chosen }, set: { activity = $0 })) {
                ForEach(activities, id: \.self) { id in
                    Text(library.exercise(id: id)?.name ?? id)
                        .labeledForMovement(training.profile.movementFlags(forExercise: id))
                        .tag(id)
                }
            }
            Button {
                app.startZoneTwo(ZoneTwo.make(exerciseID: chosen, minutes: minutes), source: ZoneTwo.catalogID(for: chosen))
            } label: {
                Label("Start Zone 2", systemImage: "heart.circle")
            }
        } header: {
            Text("Zone 2 cardio")
        } footer: {
            Text("Easy, steady cardio at 60 to 70% of your max heart rate: you can still talk in full sentences. A 5-minute warm-up, the steady part, then a 5-minute cool-down. With live heart rate on, you hear and feel a nudge when you drift out of Zone 2. Minutes count from workouts with live heart rate in Arizona Fit.")
        }
    }
}

/// A reminder to turn on live heart rate, which the nudges need.
private struct ZoneTwoHeartRateNote: View {
    @ObservedObject var heartRate: LiveHeartRate

    var body: some View {
        if heartRate.source == .off {
            Label("Turn on live heart rate in Settings > Heart rate to get nudges and count your Zone 2 minutes.",
                  systemImage: "heart.slash")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

struct HeartRateZonePicker: View {
    @Binding var zone: Int?

    var body: some View {
        Picker("Target heart-rate zone", selection: $zone) {
            Text("No target").tag(nil as Int?)
            ForEach(HeartRateRange.zones, id: \.self) { number in
                Text("Zone \(number)").tag(Optional(number))
            }
        }
    }
}

/// The current heart-rate target and whether the live reading is in it.
struct ZoneTargetBadge: View {
    let zone: Int
    let range: HeartRateRange
    @ObservedObject var heartRate: LiveHeartRate

    var body: some View {
        HStack(spacing: DesignTokens.spaceXS) {
            Text("Zone \(zone) · \(range.low)–\(range.high) bpm").monospacedDigit()
            if heartRate.isRunning, let bpm = heartRate.bpm {
                switch range.status(bpm, margin: ZoneCoach.margin) {
                case .inZone:
                    Label("In zone", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .above:
                    Label("Ease off", systemImage: "arrow.down.circle.fill").foregroundStyle(.orange)
                case .below:
                    Label("Pick it up", systemImage: "arrow.up.circle.fill").foregroundStyle(.blue)
                }
            }
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityElement(children: .combine)
    }
}
