import Charts
import SwiftUI

struct ExerciseStrengthRecordRows: View {
    let exerciseID: String
    var expandChart = false
    @EnvironmentObject private var training: TrainingStore
    @State private var confirmReset = false
    @State private var resetting = false
    @State private var resetFailed = false

    var body: some View {
        let reset = training.data.strengthScoreResetDates[exerciseID]
        let units = training.profile.units
        let scores = ExerciseHistoryScore.strengthScores(for: exerciseID, workouts: training.data.workouts, units: units)
        let record = ExerciseHistoryScore.bestStrength(in: scores, since: reset)
        LabeledContent("Best workout score") {
            if let record {
                Text(ExerciseHistoryScore.strengthDisplayValue(record.total, units: units))
            } else {
                Text("No scored workouts").foregroundStyle(.secondary)
            }
        }
        if let record {
            LabeledContent("Scored on", value: record.date.formatted(date: .abbreviated, time: .omitted))
        }
        if let reset {
            LabeledContent("Record started", value: reset.formatted(date: .abbreviated, time: .omitted))
        }
        if !scores.isEmpty {
            if expandChart {
                Text("Strength score over time").font(.subheadline.weight(.semibold))
                StrengthScoreChart(scores: scores, reset: reset, units: units)
            } else {
                DisclosureGroup("Strength score over time") {
                    StrengthScoreChart(scores: scores, reset: reset, units: units)
                }
            }
        }
        if record != nil {
            Button("Reset best score", role: .destructive) { confirmReset = true }
                .disabled(resetting)
                .confirmationDialog("Reset this exercise’s best score?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Reset best score", role: .destructive) { resetBestScore() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Only workouts started after the reset will count toward the new record. Your past scores stay in Training History.")
                }
                .alert("Couldn’t reset the best score", isPresented: $resetFailed) {
                    Button("OK", role: .cancel) {}
                }
                .onChange(of: training.generation) { _, _ in confirmReset = false }
        }
    }

    private func resetBestScore() {
        let generation = training.generation
        resetting = true
        Task {
            let success = await training.resetStrengthScore(for: exerciseID)
            resetting = false
            guard training.generation == generation else { return }
            resetFailed = !success
        }
    }
}

private struct StrengthScoreChart: View {
    let scores: [ExerciseHistoryScore.Record]
    let reset: Date?
    let units: UnitSystem
    @State private var selectedDate: Date?

    var body: some View {
        let selected = selectedDate.flatMap { date in
            scores.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            if let selected {
                LabeledContent(selected.date.formatted(date: .abbreviated, time: .shortened),
                               value: ExerciseHistoryScore.strengthDisplayValue(selected.total, units: units))
                    .font(.caption)
            }
            Chart {
                ForEach(scores) { score in
                    let isEarlier = reset.map { score.date < $0 } ?? false
                    let tint: Color = isEarlier ? .secondary : .accentColor
                    LineMark(x: .value("Workout date", score.date), y: .value("Strength score", score.total),
                             series: .value("Record period", isEarlier ? 0 : 1))
                        .foregroundStyle(tint)
                    PointMark(x: .value("Workout date", score.date), y: .value("Strength score", score.total))
                        .foregroundStyle(tint)
                        .symbolSize(score.id == selected?.id ? 70 : 20)
                }
                if let reset, let first = scores.first, reset > first.date {
                    RuleMark(x: .value("Record reset", reset))
                        .lineStyle(StrokeStyle(dash: [4, 4]))
                        .foregroundStyle(.secondary)
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartXAxisLabel("Workout date")
            .chartYAxisLabel("\(units.weightUnit)·s")
            .frame(height: 160)
            .accessibilityLabel("Strength score over time")
        }
    }
}
