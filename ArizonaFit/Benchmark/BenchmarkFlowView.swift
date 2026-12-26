import SwiftUI

/// Intro → run the four tests → enter distance → placement → build the plan.
struct BenchmarkFlowView: View {
    let request: BenchmarkRequest
    let onClose: () -> Void

    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    private enum Step { case intro, workout, distance, result }

    @State private var step: Step = .intro
    @State private var engine: WorkoutEngine?
    @State private var distanceText = ""
    @State private var result: BenchmarkResult?

    var body: some View {
        switch step {
        case .intro:
            NavigationStack {
                intro
                    .navigationTitle("Fitness benchmark")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cancel", action: onClose)
                        }
                    }
            }
        case .workout:
            let prepared = app.benchmarkPreparation(for: FitnessBenchmark.plan())
            ActiveWorkoutView(plan: prepared.plan, units: training.profile.units,
                              soreSpotChanges: prepared.soreSpotChanges, lowImpactChanges: prepared.lowImpactChanges,
                              spinalLoadChanges: prepared.spinalLoadChanges, isBenchmark: true,
                              saveFinished: { await app.saveBenchmarkWorkout($0, request: request) }, onClose: { finished in
                guard let finished else {
                    onClose()
                    return
                }
                if request.programSessionID != nil,
                   finished.summary?.endedEarly != false || finished.summary?.skippedSets != 0 {
                    onClose()
                    return
                }
                engine = finished
                if finished.log.contains(where: BenchmarkTest.runWalk12.matches) {
                    step = .distance
                } else {
                    buildResult(meters: nil)
                }
            })
        case .distance:
            NavigationStack {
                distanceForm
                    .navigationTitle("12-minute distance")
                    .navigationBarTitleDisplayMode(.inline)
            }
        case .result:
            NavigationStack {
                resultView
                    .navigationTitle("Your starting point")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    // MARK: Intro

    private var intro: some View {
        List {
            Section {
                Text("Four short tests show where you're starting. Your plan is built from the results, and you'll re-test every four weeks.")
                    .foregroundStyle(.secondary)
            }
            Section("Tests · about 25 minutes") {
                testRow("figure.strengthtraining.functional", "Push-ups", "As many good reps as you can")
                testRow("figure.core.training", "Plank", "Hold as long as you can")
                testRow("figure.cross.training", "Squats", "As many as you can in 60 seconds")
                if training.profile.lowImpact {
                    testRow("figure.walk", "12-minute walk", "Walk to cover as much distance as you can")
                } else {
                    testRow("figure.run", "12-minute run/walk", "Cover as much distance as you can")
                }
            }
            Section {
                Label("Use an outdoor route or treadmill where you can measure the distance.", systemImage: "info.circle")
                    .font(.callout)
            }
            if request.programSessionID == nil, training.canSetBenchmarkEstimate {
                Section {
                    NavigationLink("Skip benchmark and enter estimates") {
                        BenchmarkEstimateForm(profile: training.profile, onSave: onClose)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            Button {
                step = .workout
            } label: {
                Text("Begin").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
    }

    private func testRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(DesignTokens.accent)
        }
    }

    // MARK: Distance

    private var distanceForm: some View {
        Form {
            Section {
                HStack {
                    TextField("Distance", text: $distanceText)
                        .keyboardType(.decimalPad)
                        .font(.title2.monospacedDigit())
                    Text(training.profile.units.distanceUnit).foregroundStyle(.secondary)
                }
            } header: {
                Text("How far did you go in 12 minutes?")
            } footer: {
                Text("Use your treadmill, watch or a map. Leave it empty to skip the cardio score.")
            }
            Section {
                Button("Continue") {
                    buildResult(meters: parsedMeters)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var parsedMeters: Double? {
        let cleaned = distanceText.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value > 0 else { return nil }
        return training.profile.units.meters(fromDisplay: value)
    }

    // MARK: Result

    private func buildResult(meters: Double?) {
        guard let engine else { return }
        Task {
            if training.allowsOwnerServices { await health.refresh() }
            let built = FitnessBenchmark.result(from: engine.log, date: engine.summary?.startedAt ?? Date(),
                                                runWalkMeters: meters, restingHeartRate: training.allowsOwnerServices ? health.restingHeartRate : nil)
            result = built
            step = .result
        }
    }

    @ViewBuilder
    private var resultView: some View {
        if let result {
            List {
                Section("Levels (1–5)") {
                    ForEach(BenchmarkTest.allCases, id: \.self) { test in
                        LevelRow(title: test.area.title, detail: BenchmarkText.value(test, in: result, units: training.profile.units),
                                 level: result.level(for: test))
                    }
                    if let hr = result.restingHeartRate {
                        LabeledContent("Resting heart rate", value: "\(hr) bpm")
                    }
                }
                if let baseline = training.data.baselineBenchmark {
                    let comparison = BenchmarkComparison(baseline: baseline, retest: result)
                    Section("Since your first benchmark") {
                        Label("Better on \(comparison.improved) of \(comparison.compared)",
                              systemImage: comparison.meetsSuccessMetric ? "checkmark.seal.fill" : "chart.line.uptrend.xyaxis")
                            .foregroundStyle(comparison.meetsSuccessMetric ? DesignTokens.complete : .primary)
                    }
                }
                if let weakest = result.weakAreas.first {
                    Section("Focus") {
                        Text("Your plan leans on \(weakest.title.lowercased()) a little more as you go.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    NavigationLink {
                        WeightFinderListView()
                    } label: {
                        Label("Find my weights", systemImage: "scalemass")
                    }
                } header: {
                    Text("Weights")
                } footer: {
                    Text("Optional: a few test sets per lift set your starting weights. You can do this later in Settings.")
                }
                Section("Your plan") {
                    LabeledContent("Program", value: "Foundations · 4 weeks")
                    LabeledContent("Days per week", value: "\(training.profile.daysPerWeek)")
                    LabeledContent("Daily goal", value: "\(app.dailyGoalMinutes) min")
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .bottom) {
                Button {
                    if training.recordBenchmark(result, goalMinutes: app.dailyGoalMinutes,
                                                scheduledWorkoutID: request.programSessionID == nil ? nil : request.id) {
                        onClose()
                    }
                } label: {
                    Text("Start my plan").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(DesignTokens.spaceMD)
                .background(.regularMaterial)
            }
        } else {
            ProgressView()
        }
    }
}

struct LevelRow: View {
    let title: String
    let detail: String
    let level: Int?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(LocalizedStringKey(title))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let level {
                LevelBar(level: level)
            } else {
                Text("Skipped").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(level.map { "Level \($0) of 5" } ?? "Skipped")
    }
}

struct LevelBar: View {
    let level: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(index <= level ? DesignTokens.accent : Color.secondary.opacity(0.25))
                    .frame(width: 10, height: 18)
            }
        }
    }
}

enum BenchmarkText {
    static func value(_ test: BenchmarkTest, in result: BenchmarkResult, units: UnitSystem) -> String {
        guard let value = result.value(for: test) else { return "—" }
        switch test {
        case .pushUps: return "\(Int(value)) push-ups"
        case .plank: return "\(ActiveWorkoutView.clock(value)) plank"
        case .squats60: return "\(Int(value)) squats in 60 s"
        case .runWalk12:
            return String(format: "%.2f %@ in 12 min", units.displayDistance(meters: value), units.distanceUnit)
        }
    }
}
