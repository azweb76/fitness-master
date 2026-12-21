import Foundation

/// A distance-sampled route used to compare repeat efforts without counting unreliable tracks.
struct RouteComparison {
    private let samples: [RoutePoint]
    let distance: Double
    let movingSeconds: TimeInterval
    private static let tolerance = 60.0
    private static let sampleCount = 21

    init?(_ track: RouteTrack) {
        guard track.points.count >= 8,
              track.points.allSatisfy({
                  (-90...90).contains($0.latitude) && (-180...180).contains($0.longitude)
                      && (0...RouteTrack.maxAccuracy).contains($0.horizontalAccuracy)
              }) else { return nil }
        var distances = [0.0]
        var seconds: TimeInterval = 0
        for (previous, point) in zip(track.points, track.points.dropFirst()) {
            let gap = point.timestamp.timeIntervalSince(previous.timestamp)
            let meters = RouteTrack.meters(from: previous, to: point)
            guard gap.isFinite, gap > 0 else { return nil }
            var cumulative = distances[distances.count - 1]
            if point.segment == previous.segment {
                guard gap <= 90, meters <= 150, meters / gap <= RouteTrack.maxSpeed else { return nil }
                cumulative += meters
                seconds += gap
            } else if meters > Self.tolerance {
                return nil
            }
            distances.append(cumulative)
        }
        guard let distance = distances.last, distance >= 200, seconds > 0 else { return nil }
        self.distance = distance
        movingSeconds = seconds
        var index = 0
        samples = (0..<Self.sampleCount).map { sample in
            let target = distance * Double(sample) / Double(Self.sampleCount - 1)
            while index < distances.count - 1, distances[index + 1] <= target { index += 1 }
            if index == distances.count - 1 { return track.points[index] }
            let next = index + 1
            return track.points[target - distances[index] <= distances[next] - target ? index : next]
        }
    }

    var secondsPerMeter: Double { movingSeconds / distance }

    static func previousBest(for workout: CompletedWorkout, history: [CompletedWorkout]) -> Double? {
        let activity = outdoorExercises(in: workout)
        guard !activity.isEmpty, let track = workout.route, let current = Self(track) else { return nil }
        return history.lazy.compactMap { candidate -> Double? in
            guard candidate.date < workout.date, let track = candidate.route,
                  outdoorExercises(in: candidate) == activity,
                  let other = Self(track), current.matches(other) else { return nil }
            return other.secondsPerMeter
        }.min()
    }

    private static func outdoorExercises(in workout: CompletedWorkout) -> Set<String> {
        Set(workout.log.lazy.filter { !$0.skipped }.map(\.exerciseID)).intersection(OutdoorCardio.outdoorIDs)
    }

    func matches(_ other: Self) -> Bool {
        guard let first = samples.first, let last = samples.last,
              let otherFirst = other.samples.first, let otherLast = other.samples.last,
              abs(distance - other.distance) <= max(distance, other.distance) * 0.1,
              RouteTrack.meters(from: first, to: otherFirst) <= Self.tolerance,
              RouteTrack.meters(from: last, to: otherLast) <= Self.tolerance else { return false }
        return zip(samples, other.samples).filter { RouteTrack.meters(from: $0, to: $1) <= Self.tolerance }.count
            >= Self.sampleCount - 2
    }
}
