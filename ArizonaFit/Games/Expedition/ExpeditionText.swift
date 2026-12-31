import SwiftUI

extension ExpeditionLevel {
    /// "500 m" or "1.5 km".
    var distance: String {
        metres < 1000 ? String(localized: "\(metres) m") : String(localized: "\((Double(metres) / 1000).formatted()) km")
    }

    /// "Rower · 600 m".
    var requirement: String { "\(machine.shortName) · \(distance)" }

    var title: String {
        let titles = Self.titles
        return titles[(number - 1).clamped(to: 0...(titles.count - 1))]
    }

    /// In the order of the levels.
    private static let titles: [String] = [
        String(localized: "Palm Cove"), String(localized: "Blue Lagoon"), String(localized: "Sunset Pier"),
        String(localized: "Sunflower Farms"), String(localized: "Rainy Orchard"), String(localized: "Harvest Moon Creek"),
        String(localized: "Redwood Trail"), String(localized: "Misty Grove"), String(localized: "Fern River"),
        String(localized: "Echo Canyon"), String(localized: "Starlight Mesa"), String(localized: "Red Rapids"),
        String(localized: "Lantern City"), String(localized: "Umbrella Street"), String(localized: "Paper Boat Canal"),
        String(localized: "Crystal Caverns"), String(localized: "Hidden Lake"), String(localized: "Mushroom Deep"),
        String(localized: "Aurora Pass"), String(localized: "Frozen Fjord"), String(localized: "Glacier Ridge"),
        String(localized: "Crocodile River"), String(localized: "Lost Temple"), String(localized: "Firefly Hills"),
        String(localized: "Golden Dunes"), String(localized: "Caravan Road"), String(localized: "Moonlit Oasis"),
        String(localized: "Fire Mountain"), String(localized: "Ash Road"), String(localized: "Lava River"),
        String(localized: "Sky Islands"), String(localized: "Rainbow River"), String(localized: "Cloud Nine"),
        String(localized: "Stardust Stream"), String(localized: "Crater Run"), String(localized: "Moon Base"),
    ]

    /// What the course is like to ride, row or ski.
    var summary: String {
        let isRiver = machine == .rower
        return switch shape {
        case .gentle: isRiver ? String(localized: "Calm water with a light current.") : String(localized: "Gentle rises, with time to find your rhythm.")
        case .flat: isRiver ? String(localized: "Mostly still water, with a few quick currents.") : String(localized: "Flat and fast, with a few short bumps.")
        case .rollers: isRiver ? String(localized: "The current turns against you, then with you, over and over.") : String(localized: "Rolling hills, one straight after another.")
        case .steps: isRiver ? String(localized: "Each stretch runs harder against you, with calm pools between.") : String(localized: "Up in steps, each one steeper, then a long run down.")
        case .climb: isRiver ? String(localized: "One long pull against the current.") : String(localized: "One long, steady climb.")
        case .descent: isRiver ? String(localized: "Fast water that carries you, with rapids to push through.") : String(localized: "Long runs down, with hard climbs between them.")
        case .ramps: isRiver ? String(localized: "Short, fierce rapids.") : String(localized: "Steep ramps and fast drops.")
        case .jagged: isRiver ? String(localized: "Quick currents that never settle.") : String(localized: "Short, sharp climbs that never settle.")
        case .mixed: isRiver ? String(localized: "A bit of everything: calms, currents and rapids.") : String(localized: "A bit of everything: hills, ramps, flats and drops.")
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
        case .dunes: String(localized: "A giant scorpion")
        case .volcano: String(localized: "A surge of lava")
        case .skyIslands: String(localized: "An angry thundercloud")
        case .moon: String(localized: "A flying saucer")
        }
    }
}

extension ExpeditionGame.Star {
    func goal(on level: ExpeditionLevel, steadyWatts: Int) -> String {
        switch self {
        case .finish: String(localized: "Go the whole \(level.distance)")
        case .relics: relics(of: level.stops.count)
        case .power: String(localized: "Average \(ExpeditionGame.starWatts(steadyWatts: steadyWatts)) W or more")
        }
    }

    private func relics(of count: Int) -> String {
        let needed = ExpeditionGame.relicsNeeded(of: count)
        return needed < count ? String(localized: "Win \(needed) of \(count) relics") : String(localized: "Win all \(count) relics")
    }
}

extension ExpeditionDifficulty {
    var title: String {
        switch self {
        case .easy: String(localized: "Easy")
        case .medium: String(localized: "Medium")
        case .hard: String(localized: "Hard")
        case .legendary: String(localized: "Legendary")
        }
    }

    var summary: String {
        let last = ExpeditionLevel.all.count
        return String(localized: "Levels run from \(ExpeditionLevel.level(1, self).distance) to \(ExpeditionLevel.level(last, self).distance).")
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

extension RogueEchoMachine {
    var shortName: String {
        switch self {
        case .bike: String(localized: "Bike")
        case .rower: String(localized: "Rower")
        case .ski: String(localized: "Ski")
        }
    }
}
