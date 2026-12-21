import Foundation

enum CoachCopy {
    static func title(_ action: DailyCoach.Action, lowImpact: Bool = false) -> String {
        switch action {
        case .recover: String(localized: "Recover your workout")
        case .benchmark: String(localized: "Fitness benchmark")
        case .buildPlan: String(localized: "Build your plan")
        case .nextBlock: String(localized: "Start the next block")
        case .session(let session): session.scheduled.kind.suggestedTitle(lowImpact: lowImpact)
        case .indoors: String(localized: "Indoor workout")
        case .shortened(_, let indoors, _):
            indoors ? String(localized: "Shortened indoor workout") : String(localized: "Shortened workout")
        case .routine(.fiveMinutes): String(localized: "5-minute workout")
        case .routine(.mobility): String(localized: "Mobility")
        case .routine(.deskReset): String(localized: "5-minute desk reset")
        case .deferSession: String(localized: "Leave the planned workout for later")
        case .calendar(.paused): String(localized: "Training paused")
        case .calendar(.complete): String(localized: "Today's session is complete")
        case .calendar(.planEnded): String(localized: "Your training plan has ended")
        case .calendar: String(localized: "Rest day")
        case .browse: String(localized: "Browse workouts")
        }
    }

    static func alternative(_ action: DailyCoach.Action) -> String {
        switch action {
        case .session(let session) where session.partial: String(localized: "Finish remaining exercises")
        case .session(let session) where session.scheduled.kind != .benchmark: String(localized: "Do the planned workout")
        default: title(action)
        }
    }

    static func durationAndExercises(_ plan: WorkoutPlan) -> String {
        let minutes = max(1, Int(ceil(WorkoutEstimate.seconds(for: plan) / 60)))
        let count = Set(plan.blocks.map(\.exerciseID)).count
        return String(localized: "About \(minutes.formatted()) min · Exercises: \(count.formatted())")
    }

    static func reason(_ reason: DailyCoach.Reason) -> String {
        switch reason {
        case .interruptedWorkout: String(localized: "Your last workout is saved and ready to resume.")
        case .benchmarkNeeded: String(localized: "Your benchmark helps build a plan around your starting point.")
        case .planNeeded: String(localized: "Your latest benchmark can build your next plan.")
        case .blockComplete: String(localized: "You finished this block. Start the next one when you’re ready.")
        case .scheduled: String(localized: "This is the next session in your training plan.")
        case .remainingSets: String(localized: "The sets you already logged are saved. This session picks up the rest.")
        case .scheduledRetest: String(localized: "Your plan calls for a re-test to check your progress.")
        case .equipmentUnavailable: String(localized: "The planned workout needs equipment you haven’t selected.")
        case .soreSpotConflict: String(localized: "The planned workout still uses an area you marked sore.")
        case .lowImpactUnavailable: String(localized: "The planned workout couldn’t be adapted to your low-impact preference.")
        case .soreSpotSwaps: String(localized: "Some exercises change to work around your sore spots.")
        case .lowSpinalLoadUnavailable: String(localized: "The planned workout couldn’t be adapted to your low spinal load preference.")
        case .lowSpinalLoadSwaps: String(localized: "Your low spinal load preference changes some exercises.")
        case .lowImpactSwaps: String(localized: "Your low-impact preference changes some exercises.")
        case .lowReadiness: String(localized: "Your readiness is low today.")
        case .recentTraining: String(localized: "You also logged similar training recently. An easier session is available while your planned workout stays on the list.")
        case .similarActivityToday: String(localized: "You already logged a similar activity today. You can do the planned workout later.")
        case .returningAfterGap: String(localized: "It’s been at least a week since your last logged workout. An easier option is available if you want one.")
        case .buildBackUp: String(localized: "Some lifts fell short of the target last time. Check the suggested starting weights.")
        case .outdoorHeat: String(localized: "The heat check favors exercising indoors or waiting for cooler hours.")
        case .limitedTime(let minutes): String(localized: "The planned workout takes longer than the \(minutes.formatted()) minutes you have.")
        case .sessionDeferred: String(localized: "Your planned workout stays next in your plan and will be recommended again on another day.")
        case .datedSessionDeferred: String(localized: "Your workout stays on today’s calendar. Start it later or choose a new day.")
        case .previousHighEffort: String(localized: "You reported high effort in a recent workout with these exercises.")
        case .previousDiscomfort: String(localized: "Your feedback mentioned discomfort in an area this workout uses.")
        }
    }
}
