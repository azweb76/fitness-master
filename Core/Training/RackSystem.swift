import Foundation

/// A rack or all-in-one trainer and what comes with it, so a person can add its equipment in one go.
/// To add another rack, add an entry to `all`: only list contents checked against the maker's own list.
struct RackSystem: Identifiable, Hashable, Sendable {
    enum Source: CaseIterable, Hashable, Sendable {
        /// Part of the frame.
        case builtIn
        /// In the box as an attachment.
        case included
        /// Sold separately.
        case optional

        var title: String {
            switch self {
            case .builtIn: return "Built in"
            case .included: return "Comes with it"
            case .optional: return "Sold separately"
            }
        }
    }

    struct Item: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let source: Source
        /// What it adds to an equipment list.
        let equipment: Set<Equipment>
    }

    let id: String
    let name: String
    let items: [Item]
    /// Storage, clips and other parts no exercise needs, shown so the list matches the box.
    let hardware: [String]

    func items(_ source: Source) -> [Item] { items.filter { $0.source == source } }

    /// Everything that comes with the rack, plus add-ons the person already has.
    func startingSelection(owned: Set<Equipment>) -> Set<Item.ID> {
        Set(items.filter { $0.source != .optional || $0.equipment.isSubset(of: owned) }.map(\.id))
    }

    /// What the ticked items would add. Equipment already owned is never touched.
    func additions(selected: Set<Item.ID>, owned: Set<Equipment>) -> Set<Equipment> {
        items.filter { selected.contains($0.id) }
            .reduce(into: Set<Equipment>()) { $0.formUnion($1.equipment) }
            .subtracting(owned)
    }
}

extension RackSystem {
    static let all: [RackSystem] = [c20, ftr, g20Pro, g15Pro, g6, g3]

    private static func builtIn(_ name: String, _ equipment: Equipment...) -> Item {
        Item(id: name, name: name, source: .builtIn, equipment: Set(equipment))
    }

    private static func included(_ name: String, _ equipment: Equipment...) -> Item {
        Item(id: name, name: name, source: .included, equipment: Set(equipment))
    }

    private static func optional(_ name: String, _ equipment: Equipment...) -> Item {
        Item(id: name, name: name, source: .optional, equipment: Set(equipment))
    }

    private static let freeWeights = [
        optional("Bench", .bench), optional("Barbell", .barbell), optional("Weight plates", .weightPlates),
        optional("Resistance bands", .bands), optional("Suspension straps", .suspensionStraps),
    ]

    // Force USA's support article "Which Attachments Are Included with the C20, and What Is Compatible?" and its C20
    // product page, December 2026. The article counts 22 included attachments: 12 here and 10 in `hardware`.
    static let c20 = RackSystem(
        id: "force-usa-c20", name: "Force USA C20",
        items: [
            builtIn("Rack with J-cups", .barbellRack),
            builtIn("Smith machine", .smithMachine),
            builtIn("Cable machine with two weight stacks", .cableMachine),
            builtIn("Pull-up bar", .pullUpBar),
            included("Dip handle bars", .dipStation),
            included("Spotter arms", .spotterArms),
            included("Magnetic landmine", .landmine),
            included("Magnetic band pegs", .bandPegs),
            included("Lat pulldown bar", .latBar),
            included("Short bar", .cableStraightBar),
            included("EZ curl bar", .cableCurlBar),
            included("Single handles", .cableHandles),
            included("Triceps rope", .tricepsRope),
            included("Close-grip triangle and landmine handle", .closeGripHandle),
            included("Ankle cuff", .ankleCuff),
            included("Bodyweight assist strap", .assistStrap),
            optional("Leg holder and low row footplate", .latKneeHolder, .lowRowFootplate),
            optional("Sliding Bench", .bench, .legPress, .hackSquat, .legCurlMachine, .legExtensionMachine, .preacherCurlStation),
            optional("Base Bench", .bench, .legCurlMachine, .legExtensionMachine, .preacherCurlStation),
            optional("Swivel Seat", .cableSeat),
            optional("Multi-grip lat bar", .multiGripLatBar),
        ] + freeWeights,
        hardware: ["J-cups", "Dual cable connector", "Weight plate holders", "Pegboard pins", "Magnetic Olympic collars",
                   "Spring collars", "Extension chains", "Carabiners", "Barbell holder", "Floor brackets"])

    // Support article "What Comes with the FTR, and Which Attachments Fit It?", December 2026.
    static let ftr = RackSystem(
        id: "force-usa-ftr", name: "Force USA Functional Trainer Rack",
        items: [
            builtIn("Rack with J-hooks", .barbellRack),
            builtIn("Cable machine with two weight stacks", .cableMachine),
            included("Pull-up handles", .pullUpBar),
            included("Spotter arms", .spotterArms),
            included("Magnetic band pegs", .bandPegs),
            included("Single handles", .cableHandles),
            included("Triceps rope", .tricepsRope),
            included("Ankle cuff", .ankleCuff),
            optional("Dip handles", .dipStation),
            optional("Lat pulldown bar", .latBar),
            optional("Multi-grip lat bar", .multiGripLatBar),
            optional("Leg holder and low row footplate", .latKneeHolder, .lowRowFootplate),
            optional("Swivel Seat", .cableSeat),
        ] + freeWeights,
        hardware: ["J-hooks", "Storage shelf", "Pegboard pins", "Extension chains", "Carabiners", "Barbell holder", "Floor brackets"])

    // Force USA's G20 Pro product page, December 2026.
    static let g20Pro = RackSystem(
        id: "force-usa-g20-pro", name: "Force USA G20 Pro",
        items: [
            builtIn("Rack with J-hooks", .barbellRack),
            builtIn("Smith machine", .smithMachine),
            builtIn("Cable machine with two weight stacks", .cableMachine),
            builtIn("Pull-up bar", .pullUpBar),
            included("Spotter arms", .spotterArms),
            included("Landmine and handle", .landmine),
            included("Band pegs", .bandPegs),
            included("Lat pulldown bar", .latBar),
            included("Straight bars", .cableStraightBar),
            included("Close-grip handle", .closeGripHandle),
            included("V-bar", .vBar),
            included("Stirrup handles", .cableHandles),
            included("Pulldown rope", .tricepsRope),
            included("Ankle strap", .ankleCuff),
            included("Leg press plate", .legPress),
            included("Calf block", .calfRaiseMachine),
            included("Low row footplate", .lowRowFootplate),
            included("Lat pulldown knee holder", .latKneeHolder),
            optional("Dip handles", .dipStation),
            optional("Lat Row Station", .dipStation),
            optional("Jammer arms", .jammerArms),
            optional("Leg extension and curl attachment", .legExtensionMachine, .legCurlMachine),
            optional("Multi-grip lat bar", .multiGripLatBar),
        ] + freeWeights,
        hardware: ["J-hooks", "Monolifts", "Hammer grip bar", "Swing arm", "Olympic lock collars", "Spring collars",
                   "Extension chains", "Carabiners"])

    // Force USA's G15 Pro product page, December 2026.
    static let g15Pro = RackSystem(
        id: "force-usa-g15-pro", name: "Force USA G15 Pro",
        items: [
            builtIn("Rack with J-hooks", .barbellRack),
            builtIn("Smith machine", .smithMachine),
            builtIn("Cable machine", .cableMachine),
            builtIn("Pull-up bar", .pullUpBar),
            included("Spotter arms", .spotterArms),
            included("Multi-grip dip handles", .dipStation),
            included("Band pegs", .bandPegs),
            included("Lat pulldown bar", .latBar),
            included("Straight bars", .cableStraightBar),
            included("Curl bar", .cableCurlBar),
            included("Close-grip handle", .closeGripHandle),
            included("V-bar", .vBar),
            included("Stirrup handles", .cableHandles),
            included("Pulldown rope", .tricepsRope),
            included("Low row footplate", .lowRowFootplate),
            included("Lat pulldown knee holder", .latKneeHolder),
            optional("Vertical leg press", .legPress),
            optional("Jammer arms", .jammerArms),
            optional("Leg extension and curl attachment", .legExtensionMachine, .legCurlMachine),
        ] + freeWeights,
        hardware: ["J-hooks", "Olympic lock collars", "Extension chains", "Carabiners"])

    // Force USA's G6 product page, December 2026. The page lists the low row footplate both ways, so it isn't pre-ticked.
    static let g6 = RackSystem(
        id: "force-usa-g6", name: "Force USA G6",
        items: [
            builtIn("Rack with J-hooks", .barbellRack),
            builtIn("Smith machine", .smithMachine),
            builtIn("Cable machine with two weight stacks", .cableMachine),
            builtIn("Pull-up bar", .pullUpBar),
            included("Spotter arms", .spotterArms),
            included("Landmine", .landmine),
            included("Multi-grip dip handles", .dipStation),
            included("Band pegs", .bandPegs),
            included("Lat pulldown bar", .latBar),
            included("Straight bar", .cableStraightBar),
            included("Close-grip handle", .closeGripHandle),
            included("V-bar", .vBar),
            included("Stirrup handles", .cableHandles),
            included("Pulldown rope", .tricepsRope),
            included("Leg press plate", .legPress),
            included("Lat pulldown knee holder", .latKneeHolder),
            optional("Low row footplate", .lowRowFootplate),
            optional("Jammer arms", .jammerArms),
            optional("Leg developer", .legExtensionMachine, .legCurlMachine),
        ] + freeWeights,
        hardware: ["J-hooks", "Sport handle", "Abdominal crunch handles", "Olympic lock collars", "Spring collars",
                   "Extension chains", "Carabiners"])

    // Force USA's G3 product page, December 2026.
    static let g3 = RackSystem(
        id: "force-usa-g3", name: "Force USA G3",
        items: [
            builtIn("Rack with J-hooks", .barbellRack),
            builtIn("Smith machine", .smithMachine),
            builtIn("Plate-loaded cable machine", .cableMachine),
            builtIn("Pull-up bar", .pullUpBar),
            included("Spotter arms", .spotterArms),
            included("Landmine and handle", .landmine),
            included("Band pegs", .bandPegs),
            included("Straight bars", .cableStraightBar),
            included("Stirrup handles", .cableHandles),
            included("Pulldown rope", .tricepsRope),
            optional("Lat pulldown seat", .latKneeHolder),
            optional("Low row footplate", .lowRowFootplate),
            optional("Leg press attachment", .legPress),
            optional("Dip handles", .dipStation),
            optional("Jammer arms", .jammerArms),
        ] + freeWeights,
        hardware: ["J-hooks", "Olympic lock collars", "Spring collars", "Carabiners"])
}
