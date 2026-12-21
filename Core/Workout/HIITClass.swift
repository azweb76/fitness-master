import Foundation

/// A coach-style HIIT class you can do at home: a warm-up, cardio and strength-floor stations in turn,
/// a Tabata finisher and a cool-down, built from the equipment you own. The focus rotates day to day
/// and the same day always gives the same class.
enum HIITClass {
    enum Focus: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
        case totalBody, lowerBody, upperBodyCore, power

        var id: String { rawValue }

        var title: String {
            switch self {
            case .totalBody: return "Total body"
            case .lowerBody: return "Lower body burn"
            case .upperBodyCore: return "Upper body + core"
            case .power: return "Power"
            }
        }

        var subtitle: String {
            switch self {
            case .totalBody: return "Legs, push, pull and core in every round"
            case .lowerBody: return "Squats, lunges and hinges between cardio pushes"
            case .upperBodyCore: return "Push, pull and core, with cardio to keep the heart rate up"
            case .power: return "Jumps, swings and longer all-out pushes"
            }
        }

        /// The movement in each slot of the floor stations, station by station.
        fileprivate var floorSlots: [[Slot]] {
            switch self {
            case .totalBody: return [[.squat, .push, .core], [.hinge, .pull, .lunge], [.squat, .push, .core]]
            case .lowerBody: return [[.squat, .lunge, .hinge], [.lunge, .hinge, .core], [.squat, .hinge, .lunge]]
            case .upperBodyCore: return [[.push, .pull, .core], [.push, .pull, .core], [.pull, .push, .core]]
            case .power: return [[.jump, .push, .swing], [.lunge, .pull, .core], [.jump, .push, .core]]
            }
        }
    }

    /// Class lengths offered, in minutes.
    static let lengths = [30, 45, 60]

    /// The focus for a day: it rotates so a class every day doesn't repeat for four days.
    static func focus(for date: Date, calendar: Calendar = .current) -> Focus {
        let day = calendar.ordinality(of: .day, in: .era, for: calendar.startOfDay(for: date)) ?? 0
        return Focus.allCases[day % Focus.allCases.count]
    }

    /// A number that stays the same all day, so the same day gives the same class.
    static func seed(for date: Date, calendar: Calendar = .current) -> Int {
        calendar.ordinality(of: .day, in: .era, for: calendar.startOfDay(for: date)) ?? 0
    }

    static let floorWork = 40
    static let floorRest = 20
    static let floorRounds = 3
    /// Rest after each station before the next one starts.
    static let stationChange = 45

    /// `lowImpact` builds the class with no jumping or running: step jacks, marches, step-back burpees and
    /// low-impact machines in place of jumps, runs and the treadmill.
    static func make(focus: Focus, minutes: Int, equipment: Set<Equipment>, seed: Int, lowImpact: Bool = false,
                     library: ExerciseLibrary = .bundled) -> WorkoutPlan {
        let owned = equipment
        let length = lengths.min { abs($0 - minutes) < abs($1 - minutes) } ?? 45
        var picker = Picker(owned: owned, seed: seed, lowImpact: lowImpact, library: library)
        var blocks: [PlannedBlock] = warmUp(long: length >= 45)

        let cardio = cardioStations(focus: focus, length: length, picker: &picker)
        let floors = focus.floorSlots.prefix(length >= 60 ? 3 : (length >= 45 ? 2 : 1))
        for (index, slots) in floors.enumerated() {
            if index < cardio.count { blocks += cardio[index] }
            blocks += floorStation(number: index + 1, slots: slots, picker: &picker)
        }
        // At 30 minutes the second, shorter cardio station comes after the floor.
        if cardio.count > floors.count { blocks += cardio[floors.count...].flatMap { $0 } }
        blocks += finisher(focus: focus, picker: &picker)
        blocks += coolDown(long: length >= 45)

        let plan = WorkoutPlan(title: "HIIT class · \(focus.title) · \(length) min" + (lowImpact ? " · low impact" : ""),
                               blocks: blocks)
        // The warm-up's jumping jacks and jog, and anything else left, get their low-impact versions.
        return lowImpact ? LowImpact.adjust(plan, library: library).plan : plan
    }

    /// Size a scheduled class to the training day's budget, keeping the warm-up and cool-down.
    static func trainingSession(minutes: Int, equipment: Set<Equipment>, seed: Int,
                                lowImpact: Bool, library: ExerciseLibrary) -> WorkoutPlan {
        let full = make(focus: .totalBody, minutes: minutes, equipment: equipment, seed: seed,
                        lowImpact: lowImpact, library: library)
        let warmUp = full.blocks.filter { $0.section == .warmUp }
        let coolDown = full.blocks.filter { $0.section == .coolDown }
        var plan = WorkoutPlan(title: "HIIT intervals", blocks: warmUp + coolDown)
        var insertion = warmUp.count
        let budget = TimeInterval(minutes * 60)
        for block in full.blocks where block.section == .main {
            plan.blocks.insert(block, at: insertion)
            guard WorkoutEstimate.seconds(for: plan) <= budget else {
                plan.blocks.remove(at: insertion)
                break
            }
            insertion += 1
        }
        return plan
    }

    // MARK: Stations

    private static func timed(_ id: String, _ seconds: Int, rest: Recovery = .none, section: WorkoutSection,
                              label: String? = nil) -> PlannedBlock {
        var block = PlannedBlock(id, section: section, sets: [PlannedSet(.duration(seconds: seconds), recovery: rest)])
        block.label = label
        return block
    }

    private static func warmUp(long: Bool) -> [PlannedBlock] {
        var blocks = [
            timed("jumping-jacks", 60, section: .warmUp),
            timed("worlds-greatest-stretch", 60, section: .warmUp),
            timed(ExerciseLibrary.ID.airSquat, 45, section: .warmUp),
            timed(OutdoorCardio.jogInPlace, 60, rest: .rest(stationChange), section: .warmUp),
        ]
        if long { blocks.insert(timed("cat-cow", 45, section: .warmUp), at: 2) }
        return blocks
    }

    private static func coolDown(long: Bool) -> [PlannedBlock] {
        var blocks = [
            timed(OutdoorCardio.indoorWalk, 60, section: .coolDown),
            timed("hamstring-stretch", 45, section: .coolDown),
            timed("quad-stretch", 45, section: .coolDown),
        ]
        if long {
            blocks.append(timed("hip-flexor-stretch", 45, section: .coolDown))
            blocks.append(timed("childs-pose", 60, section: .coolDown))
        }
        return blocks
    }

    /// Cardio stations: hard pushes with an easy march or walk between.
    private static func cardioStations(focus: Focus, length: Int, picker: inout Picker) -> [[PlannedBlock]] {
        let hard = focus == .power ? 45 : 40
        func station(_ number: Int, rounds: Int, work: Int, easy: Int, moves: [String]) -> [PlannedBlock] {
            (0..<rounds).map { round in
                let last = round == rounds - 1
                var block = PlannedBlock(moves[round % moves.count],
                                         sets: [PlannedSet(.duration(seconds: work),
                                                           recovery: last ? .rest(stationChange) : .walk(easy))])
                block.label = "Cardio \(number)"
                return block
            }
        }
        // Station 1: one steady machine or jog, pushed hard; later stations alternate two moves.
        let steady = picker.cardio(steady: true)
        let first = station(1, rounds: 5, work: 60, easy: 30, moves: [steady])
        let pair = [picker.cardio(steady: false), picker.cardio(steady: false)]
        let second = station(2, rounds: length >= 45 ? 6 : 4, work: hard, easy: 20, moves: pair)
        guard length >= 60 else { return [first, second] }
        let third = station(3, rounds: 5, work: hard, easy: 30, moves: [picker.cardio(steady: true), picker.cardio(steady: false)])
        return [first, second, third]
    }

    /// Three strength moves, round-robin for three rounds: 40 s on, 20 s to switch.
    private static func floorStation(number: Int, slots: [Slot], picker: inout Picker) -> [PlannedBlock] {
        let moves = slots.map { picker.strength($0) }
        var blocks: [PlannedBlock] = []
        for round in 0..<floorRounds {
            for (index, move) in moves.enumerated() {
                let last = round == floorRounds - 1 && index == moves.count - 1
                var block = PlannedBlock(move, sets: [PlannedSet(.duration(seconds: floorWork),
                                                                 recovery: .rest(last ? stationChange : floorRest))])
                block.label = "Floor \(number)"
                blocks.append(block)
            }
        }
        return blocks
    }

    /// Tabata to finish: 8 × 20 s all out, 10 s rest, two moves taking turns.
    private static func finisher(focus: Focus, picker: inout Picker) -> [PlannedBlock] {
        let moves = [picker.finisher(), picker.finisher()]
        return (0..<8).map { round in
            var block = PlannedBlock(moves[round % 2], sets: [PlannedSet(.duration(seconds: 20),
                                                                         recovery: round == 7 ? .rest(30) : .rest(10))])
            block.label = "Finisher"
            return block
        }
    }

    // MARK: Picking moves

    fileprivate enum Slot {
        case squat, lunge, hinge, push, pull, core, jump, swing
    }

    /// Chooses moves from short lists of class-friendly exercises the person can do, rotating with the seed
    /// and not repeating within a class while there are others to pick.
    private struct Picker {
        let owned: Set<Equipment>
        let seed: Int
        let lowImpact: Bool
        let library: ExerciseLibrary
        var used: Set<String> = []

        init(owned: Set<Equipment>, seed: Int, lowImpact: Bool, library: ExerciseLibrary) {
            self.owned = owned
            self.seed = abs(seed)
            self.lowImpact = lowImpact
            self.library = library
        }

        static let pools: [Slot: [String]] = [
            .squat: ["goblet-squat", "kb-goblet-squat", "db-sumo-squat", "db-thruster", ExerciseLibrary.ID.airSquat, "wall-sit"],
            .lunge: ["db-walking-lunge", "db-split-squat", "reverse-lunge", "lateral-lunge", "db-step-up", "step-up"],
            .hinge: ["kb-swing", "db-rdl", "db-hip-thrust", "db-single-leg-rdl", "glute-bridge", "single-leg-glute-bridge"],
            .push: ["db-floor-press", "db-shoulder-press", ExerciseLibrary.ID.pushUp, "db-arnold-press", "band-chest-press",
                    "incline-push-up", "pike-push-up"],
            .pull: ["db-row", "db-bent-over-row", "db-renegade-row", "band-row", "band-face-pull", "db-rear-delt-fly", "superman"],
            .core: ["mountain-climbers", "bicycle-crunch", ExerciseLibrary.ID.plank, "dead-bug", "db-russian-twist", "side-plank", "bird-dog"],
            .jump: ["jump-squat", "db-thruster", "burpee", "goblet-squat", ExerciseLibrary.ID.airSquat],
            .swing: ["kb-swing", "db-rdl", "db-hip-thrust", "glute-bridge"],
        ]

        static let steadyCardio = [OutdoorCardio.treadmillRun, "rowing-machine", "stationary-bike", OutdoorCardio.jogInPlace]
        static let burstCardio = ["high-knees", "jumping-jacks", "mountain-climbers", "jump-rope", "burpee", OutdoorCardio.jogInPlace]
        static let finishers = ["burpee", "high-knees", "jump-squat", "mountain-climbers", "jumping-jacks"]

        private func available(_ ids: [String]) -> [String] {
            var listed = ids
            if lowImpact {
                // Low-impact versions in the same place in the list, once each; no running on the treadmill.
                var seen = Set<String>()
                listed = ids.map(LowImpact.alternative(for:)).filter { seen.insert($0).inserted }
            }
            return listed.filter { library.exercise(id: $0)?.isAvailable(with: owned) == true }
        }

        /// From a list in order of preference: the first unused of the owned ones, rotated by the seed among
        /// the top few so classes vary from day to day.
        private mutating func pick(_ ids: [String], spread: Int) -> String {
            let options = available(ids)
            guard !options.isEmpty else { return ExerciseLibrary.ID.airSquat }
            let fresh = options.filter { !used.contains($0) }
            let pool = Array((fresh.isEmpty ? options : fresh).prefix(spread))
            let choice = pool[seed % pool.count]
            used.insert(choice)
            return choice
        }

        mutating func strength(_ slot: Slot) -> String { pick(Self.pools[slot] ?? [], spread: 3) }

        /// A steady machine (gym) or a jog in place, or a burst move.
        mutating func cardio(steady: Bool) -> String {
            steady ? pick(Self.steadyCardio, spread: 2) : pick(Self.burstCardio, spread: 4)
        }

        mutating func finisher() -> String { pick(Self.finishers, spread: 3) }
    }
}
