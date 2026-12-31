import Foundation

extension RidePlan {
    /// The same ride on another trail.
    func onTrail(_ seed: UInt64, riderKilograms: Double?) -> RidePlan {
        var plan = self
        plan.seed = seed
        if let riderKilograms, riderKilograms > 20 { plan.riderKilograms = riderKilograms }
        return plan
    }
}

/// The workout behind a ride: one continuous set on the bike.
extension WorkoutEngine {
    /// The library's bike for a trainer. An Echo Bike has its own.
    static let rideExerciseID = "stationary-bike"

    static func ride(title: String) -> WorkoutEngine {
        WorkoutEngine(plan: WorkoutPlan(title: title, blocks: [PlannedBlock(rideExerciseID, sets: [PlannedSet(.maxDuration)])]))
    }

    /// This ride ended at `date`. A paused ride stopped when it was paused. Nil before it starts.
    func endingRide(_ ride: BikeRide, peakWatts: Double, power: [EchoPowerSample], at date: Date) -> WorkoutEngine? {
        let totals = FitnessMachineSummary(distanceMeters: Int(ride.distance.rounded()), energyKilocalories: ride.kilocalories,
                                           peakPowerWatts: Int(peakWatts.rounded()))
        return endingGame(at: date, on: .bike, totals: totals, power: power)
    }
}
