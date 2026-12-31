import Foundation

/// ANT+ fitness equipment control (FE-C), which Tacx trainers also speak over Bluetooth.
/// The NEO series is steered this way: a slope goes in, and the trainer works out the force.
enum FitnessEquipment {
    static let serviceUUID = "6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E"
    /// The trainer reports here.
    static let reportUUID = "6E40FEC2-B5A3-F393-E0A9-E50E24DCCA9E"
    /// Commands are written here.
    static let commandUUID = "6E40FEC3-B5A3-F393-E0A9-E50E24DCCA9E"

    /// The numbers of the pages used here.
    enum Page {
        static let general: UInt8 = 16
        static let trainer: UInt8 = 25
        static let wind: UInt8 = 50
        static let slope: UInt8 = 51
        static let rider: UInt8 = 55
        static let request: UInt8 = 70
        static let answer: UInt8 = 71
    }

    // MARK: Commands

    /// An eight-byte page as the trainer takes it: sync, length, acknowledged data, channel 5, the page, and a check byte.
    static func message(_ page: [UInt8]) -> [UInt8] {
        let bytes: [UInt8] = [0xA4, 0x09, 0x4F, 0x05] + page
        return bytes + [bytes.reduce(0, ^)]
    }

    /// The road's slope (rise over run) and how much the tires hold back.
    static func slope(_ grade: Double, rolling: Double = TrainerRoad.rolling) -> [UInt8] {
        let raw = Int(((grade * 100 + 200) * 100).rounded()).clamped(to: 0...40_000)
        let coefficient = Int((rolling / 0.00005).rounded()).clamped(to: 0...254)
        return message([Page.slope, 0xFF, 0xFF, 0xFF, 0xFF, UInt8(raw & 0xFF), UInt8(raw >> 8), UInt8(coefficient)])
    }

    /// Air resistance in kg/m, with no wind and nobody to draft.
    static func wind(_ drag: Double = TrainerRoad.drag) -> [UInt8] {
        message([Page.wind, 0xFF, 0xFF, 0xFF, 0xFF, UInt8(Int((drag * 100).rounded()).clamped(to: 0...186)), 127, 100])
    }

    /// The weight the trainer moves up its hills, and feels as momentum.
    static func rider(kilograms: Double, bikeKilograms: Double = TrainerRoad.bikeKilograms) -> [UInt8] {
        let rider = Int((kilograms * 100).rounded()).clamped(to: 0...65_534)
        let bike = Int((bikeKilograms * 20).rounded()).clamped(to: 0...1_000)
        // A 0.70 m wheel, and no real gear ratio given.
        return message([Page.rider, UInt8(rider & 0xFF), UInt8(rider >> 8), 0xFF, UInt8((bike & 0xF) << 4), UInt8(bike >> 4), 70, 0])
    }

    /// Asks the trainer to send a page once.
    static func request(_ page: UInt8) -> [UInt8] {
        message([Page.request, 0xFF, 0xFF, 0xFF, 0xFF, 0x80, page, 0x01])
    }

    // MARK: Reports

    enum Report: Equatable, Sendable {
        /// Metres a second at the wheel.
        case speed(Double?)
        case effort(watts: Int?, cadence: Int?)
        /// What became of the last command the trainer took: 0 is done, 1 failed, 2 not supported, 3 rejected.
        case answer(page: UInt8, status: UInt8)
    }

    /// The reports in one notification. Bluetooth has its own checksum, so the check byte isn't tested again.
    static func reports(in bytes: [UInt8]) -> [Report] {
        var reports: [Report] = [], start = 0
        while let sync = bytes[start...].firstIndex(of: 0xA4) {
            guard sync + 12 <= bytes.count else { break }
            guard bytes[sync + 1] == 9 else {
                start = sync + 1
                continue
            }
            if let report = report(page: Array(bytes[(sync + 4)..<(sync + 12)])) { reports.append(report) }
            start = min(sync + 13, bytes.count)
        }
        return reports
    }

    private static func report(page: [UInt8]) -> Report? {
        // The top bit of a page number only toggles.
        switch page[0] & 0x7F {
        case Page.general:
            let raw = Int(page[4]) | Int(page[5]) << 8
            return .speed(raw == 0xFFFF ? nil : Double(raw) / 1000)
        case Page.trainer:
            let watts = Int(page[5]) | Int(page[6] & 0x0F) << 8
            return .effort(watts: watts == 0xFFF ? nil : watts, cadence: page[2] == 0xFF ? nil : Int(page[2]))
        case Page.answer:
            return .answer(page: page[1], status: page[3])
        default:
            return nil
        }
    }
}
