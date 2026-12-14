import Foundation
import Combine

/// Owns `TrainingData` and saves it to disk after every change.
@MainActor
final class TrainingStore: ObservableObject {
    @Published private(set) var data: TrainingData

    private let file: JSONFileStore<TrainingData>
    private let generator = ProgramGenerator()

    init(file: JSONFileStore<TrainingData> = .applicationSupport(named: "training.json")) {
        self.file = file
        self.data = (try? file.load()) ?? TrainingData()
    }

    var log: TrainingLog { TrainingLog(workouts: data.workouts) }

    /// Log that also counts workouts from other apps (read from Apple Health) toward goals and streak.
    func log(including external: [ExternalWorkout]) -> TrainingLog {
        TrainingLog(workouts: data.workouts, external: external)
    }
    var profile: TrainingProfile { data.profile }
    var hasBenchmark: Bool { !data.benchmarks.isEmpty }

    func completeOnboarding(profile: TrainingProfile) {
        update {
            $0.profile = profile
            $0.hasCompletedOnboarding = true
        }
    }

    func updateProfile(_ change: (inout TrainingProfile) -> Void) {
        update { change(&$0.profile) }
    }

    /// Saves a benchmark and starts a fresh Foundations block from it.
    func recordBenchmark(_ result: BenchmarkResult, goalMinutes: Int) {
        update {
            $0.benchmarks.append(result)
            $0.program = generator.foundations(ProgramInputs(
                benchmark: result, equipment: $0.profile.equipment,
                dailyGoalMinutes: goalMinutes, daysPerWeek: $0.profile.daysPerWeek))
            $0.programStartedAt = result.date
        }
    }

    /// Rebuilds the current block from the latest benchmark (after equipment / days / goal changes).
    /// Workouts already done stay in history; the new block starts at week 1.
    func rebuildProgram(goalMinutes: Int, now: Date = Date()) {
        guard let latest = data.latestBenchmark else { return }
        update {
            $0.program = generator.foundations(ProgramInputs(
                benchmark: latest, equipment: $0.profile.equipment,
                dailyGoalMinutes: goalMinutes, daysPerWeek: $0.profile.daysPerWeek))
            $0.programStartedAt = now
        }
    }

    func record(_ workout: CompletedWorkout) {
        update { $0.workouts.append(workout) }
    }

    func deleteWorkout(id: UUID) {
        update { $0.workouts.removeAll { $0.id == id } }
    }

    func resetAll() {
        update { $0 = TrainingData() }
    }

    private func update(_ change: (inout TrainingData) -> Void) {
        change(&data)
        do {
            try file.save(data)
        } catch {
            assertionFailure("Saving training data failed: \(error)")
        }
    }
}
