import SwiftUI

extension GameKind {
    var title: String {
        switch self {
        case .gapJumper: String(localized: "Gap jumper")
        case .hillClimb: String(localized: "Hill climb")
        case .rocketLaunch: String(localized: "Rocket launch")
        case .zombieChase: String(localized: "Zombie chase")
        case .longship: String(localized: "Longship race")
        case .slalom: String(localized: "Downhill slalom")
        }
    }

    var tagline: String {
        switch self {
        case .gapJumper: String(localized: "Build speed and leap the rooftops")
        case .hillClimb: String(localized: "Climb red rock country against your ghost")
        case .rocketLaunch: String(localized: "Hold the right power for each fuel ring")
        case .zombieChase: String(localized: "Outrun the horde until sunrise")
        case .longship: String(localized: "Row your crew past three rivals")
        case .slalom: String(localized: "Pull through the gates")
        }
    }

    var rules: [String] {
        switch self {
        case .gapJumper: [
            String(localized: "Your watts are your speed along the roofs."),
            String(localized: "The sign at each edge shows the watts that clear the gap. It turns green when you’re fast enough."),
            String(localized: "Fall three times and the ride is over.")]
        case .hillClimb: [
            String(localized: "The steeper the road, the more watts hold your speed. Ease off on a climb and you slide back."),
            String(localized: "Every new course is different. Finished courses are saved so you can ride them again against your best."),
            String(localized: "Watch for the signs: they mark the steep kickers.")]
        case .rocketLaunch: [
            String(localized: "Your watts are thrust. Ease off and gravity pulls you down."),
            String(localized: "Match the watts on each ring to fly through it and refuel."),
            String(localized: "Rings in a row give a bigger boost. The flight ends when the tank is empty.")]
        case .zombieChase: [
            String(localized: "Stay above the target watts to pull away from the horde. Drop below and they close in."),
            String(localized: "About once a minute a sprinter breaks loose. Go all out for ten seconds to shake it."),
            String(localized: "Three bites and it’s over. Last until sunrise to win.")]
        case .longship: [
            String(localized: "Power moves the ship, and your stroke rate moves the oars."),
            String(localized: "Between 20 and 30 strokes a minute the crew rows in time and the ship runs a little faster."),
            String(localized: "Pass all three rival ships before the finish.")]
        case .slalom: [
            String(localized: "Every pull sends you down the slope. The faster you ski, the twistier the course."),
            String(localized: "Your power also turns the skis, so keep it up through the turns you’ve set up."),
            String(localized: "Gates in a row raise your multiplier, up to five times.")]
        }
    }

    /// "Pedal to start", for the machine this game uses.
    var startPrompt: LocalizedStringKey {
        switch machine {
        case .bike: "Pedal to start"
        case .rower: "Row to start"
        case .ski: "Pull to start"
        }
    }

    /// How a result reads: a time, points, or kilometres.
    func describe(_ result: Int) -> String {
        switch self {
        case .hillClimb, .longship: ActiveWorkoutView.clock(TimeInterval(result))
        case .rocketLaunch: String(localized: "\(result) km")
        case .gapJumper, .zombieChase, .slalom: String(localized: "\(result) points")
        }
    }
}

enum GamePlace {
    static func text(_ place: Int) -> String {
        switch place {
        case 1: String(localized: "1st")
        case 2: String(localized: "2nd")
        case 3: String(localized: "3rd")
        default: String(localized: "4th")
        }
    }
}
