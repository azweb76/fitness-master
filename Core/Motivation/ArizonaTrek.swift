import Foundation

/// A stop on the virtual trek from Tucson to the Grand Canyon.
struct TrekStop: Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    /// Miles from the start of the trek.
    let mile: Double
    let symbol: String
    /// A short fact shown on the stop's card when you reach it.
    let fact: String
}

/// Where workout minutes have taken you on the trek.
struct TrekPosition: Hashable, Sendable {
    /// All miles ever, across every finished trek.
    var totalMiles: Double
    /// Treks finished (reached the Grand Canyon).
    var completedTreks: Int
    /// Miles into the current trek.
    var miles: Double
    /// Stops reached on the current trek, the start included.
    var reached: [TrekStop]
    /// The next stop, and how far away it is.
    var next: TrekStop
    var milesToNext: Double { max(next.mile - miles, 0) }
    /// 0...1 along the whole current trek.
    var progress: Double { miles / ArizonaTrek.length }
    var current: TrekStop { reached.last ?? ArizonaTrek.stops[0] }
}

/// Every workout minute, from any source, moves you a tenth of a mile along a trail across Arizona.
enum ArizonaTrek {
    static let milesPerMinute = 0.1

    static let stops: [TrekStop] = [
        TrekStop(id: "tucson", name: "Tucson", mile: 0, symbol: "sun.max.fill",
                 fact: "Saguaro National Park sits on both sides of Tucson. A saguaro can live more than 150 years."),
        TrekStop(id: "picacho", name: "Picacho Peak", mile: 45, symbol: "mountain.2.fill",
                 fact: "Picacho Peak rises about 1,500 feet above the desert floor, and its spring wildflowers are famous."),
        TrekStop(id: "phoenix", name: "Phoenix", mile: 115, symbol: "building.2.fill",
                 fact: "South Mountain Park in Phoenix is one of the largest city parks in the country, with over 50 miles of trails."),
        TrekStop(id: "montezuma", name: "Montezuma Castle", mile: 205, symbol: "house.fill",
                 fact: "The Sinagua people built this cliff dwelling more than 800 years ago, high in a limestone cliff."),
        TrekStop(id: "sedona", name: "Sedona", mile: 230, symbol: "triangle.fill",
                 fact: "Sedona's red rocks get their color from iron oxide, the same thing that makes rust."),
        TrekStop(id: "flagstaff", name: "Flagstaff", mile: 260, symbol: "moon.stars.fill",
                 fact: "Flagstaff sits at about 7,000 feet and was the world's first International Dark Sky City."),
        TrekStop(id: "grand-canyon", name: "Grand Canyon", mile: 340, symbol: "flag.checkered",
                 fact: "The Grand Canyon is about a mile deep and 277 river miles long. You made it!"),
    ]

    static var length: Double { stops[stops.count - 1].mile }

    static func position(minutes: Double) -> TrekPosition {
        let total = max(minutes, 0) * milesPerMinute
        let completed = Int(total / length)
        let miles = total - Double(completed) * length
        let reached = stops.filter { $0.mile <= miles }
        let next = stops.first { $0.mile > miles } ?? stops[stops.count - 1]
        return TrekPosition(totalMiles: total, completedTreks: completed, miles: miles, reached: reached, next: next)
    }

    /// Stops passed going from `before` to `after` total minutes (the finish counts as the Grand Canyon).
    static func stopsPassed(fromMinutes before: Double, toMinutes after: Double) -> [TrekStop] {
        let start = max(before, 0) * milesPerMinute, end = max(after, 0) * milesPerMinute
        guard end > start else { return [] }
        var passed: [TrekStop] = []
        var lap = Int(start / length)
        while Double(lap) * length <= end {
            for stop in stops.dropFirst() {
                let at = Double(lap) * length + stop.mile
                if at > start, at <= end { passed.append(stop) }
            }
            lap += 1
        }
        return passed
    }
}
