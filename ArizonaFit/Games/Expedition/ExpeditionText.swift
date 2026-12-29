import SwiftUI

extension ExpeditionLevel {
    var title: String {
        switch landscape {
        case .cove: String(localized: "Palm Cove")
        case .farmland: String(localized: "Sunflower Farms")
        case .redwoods: String(localized: "Redwood Trail")
        case .canyon: String(localized: "Echo Canyon")
        case .lanternCity: String(localized: "Lantern City")
        case .cavern: String(localized: "Crystal Caverns")
        case .icePass: String(localized: "Aurora Pass")
        case .jungle: String(localized: "Lost Temple")
        case .volcano: String(localized: "Fire Mountain")
        case .skyIslands: String(localized: "Sky Islands")
        }
    }

    /// What the course is like to ride, row or ski.
    var summary: String {
        switch landscape {
        case .cove: String(localized: "Gentle dunes along the lagoon.")
        case .farmland: String(localized: "Rolling hills, one straight after another.")
        case .redwoods: String(localized: "One long, steady climb under the big trees.")
        case .canyon: String(localized: "Steep ramps and fast drops through the gorge.")
        case .lanternCity: String(localized: "Flat and fast, with sprints through the streets.")
        case .cavern: String(localized: "Down into the dark, then a hard way back out.")
        case .icePass: String(localized: "Up to the pass in steps, then a long run down.")
        case .jungle: String(localized: "Short, sharp climbs that never settle.")
        case .volcano: String(localized: "Steeper all the way to the crater.")
        case .skyIslands: String(localized: "Everything so far, once more, above the clouds.")
        }
    }

    /// What chases you here.
    var chaser: String {
        switch landscape {
        case .cove: String(localized: "A giant wave")
        case .farmland: String(localized: "Angry geese")
        case .redwoods: String(localized: "A runaway log")
        case .canyon: String(localized: "A dust devil")
        case .lanternCity: String(localized: "The festival dragon")
        case .cavern: String(localized: "A cloud of bats")
        case .icePass: String(localized: "An avalanche")
        case .jungle: String(localized: "A rolling stone")
        case .volcano: String(localized: "A surge of lava")
        case .skyIslands: String(localized: "An angry thundercloud")
        }
    }
}

extension ExpeditionGame.Star {
    func goal(on level: ExpeditionLevel) -> String {
        switch self {
        case .finish: String(localized: "Reach the end")
        case .relics: String(localized: "Win all \(level.stops.count) relics")
        case .time: String(localized: "Finish in \(ActiveWorkoutView.clock(ExpeditionGame.starTime(for: level))) or less")
        }
    }
}

extension GameConfiguration {
    /// The name over a game and on its saved workout.
    var title: String {
        guard kind == .expedition else { return kind.title }
        let level = ExpeditionLevel.level(level)
        return String(localized: "Expedition \(level.number): \(level.title)")
    }
}
