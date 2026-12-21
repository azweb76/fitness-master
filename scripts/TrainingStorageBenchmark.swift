import Darwin
import Foundation

/// Compile with the shared Core sources using swiftc -O -whole-module-optimization.
/// Run once per fixture size so peak RSS is isolated to that case.
@main
struct TrainingStorageBenchmark {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 3, let count = Int(arguments[1]), (1...5_000).contains(count),
              let points = Int(arguments[2]), (0...500).contains(points) else {
            print("Usage: training-storage-benchmark WORKOUT_COUNT POINTS_PER_ROUTE")
            return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("training.json")
        let store = JSONFileStore<TrainingData>(url: file)
        let original = fixture(count: count, points: points)
        let clock = ContinuousClock()

        var start = clock.now
        try store.save(original)
        let save = start.duration(to: clock.now)
        let bytes = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0

        start = clock.now
        guard let restored = try store.load() else { throw CocoaError(.fileReadNoSuchFile) }
        let load = start.duration(to: clock.now)
        precondition(original == restored)

        start = clock.now
        let merged = TrainingMerge.merge(local: original, remote: restored)
        let merge = start.duration(to: clock.now)
        precondition(original == merged)

        var usage = rusage()
        let peakRSS = getrusage(RUSAGE_SELF, &usage) == 0 ? usage.ru_maxrss : 0
        print("\(count) workouts, \(points) points per route, \(bytes) JSON bytes, " +
              "save \(save), load \(load), merge \(merge), peak RSS \(peakRSS) bytes")
    }

    private static func fixture(count: Int, points: Int) -> TrainingData {
        let epoch = Date(timeIntervalSince1970: 1_800_000_000)
        var data = TrainingData()
        for index in 0..<count {
            let start = epoch.addingTimeInterval(Double(index) * 3_600)
            let duration = max(480, points * 4)
            let track = (0..<points).map { point in
                RoutePoint(latitude: 33.4 + Double(point) * 0.0001, longitude: -112.1, altitude: nil,
                           timestamp: start.addingTimeInterval(Double(point) * 4), horizontalAccuracy: 5)
            }
            data.workouts.append(CompletedWorkout(title: "Walk", summary: WorkoutSummary(
                startedAt: start, endedAt: start.addingTimeInterval(Double(duration)), activeSeconds: duration,
                completedSets: 1, skippedSets: 0, volume: 0, endedEarly: false), log: [],
                route: track.isEmpty ? nil : RouteTrack(points: track)))
        }
        return data
    }
}
