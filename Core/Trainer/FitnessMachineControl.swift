import Foundation

/// Commands of the standard Bluetooth fitness machine service (FTMS), for trainers that take a slope that way.
enum FitnessMachineControl {
    static let serviceUUID = "1826"
    static let featureUUID = "2ACC"
    static let bikeDataUUID = "2AD2"
    static let controlUUID = "2AD9"

    static let takeControl: [UInt8] = [0x00]
    static let start: [UInt8] = [0x07]

    /// A road with no wind. Unlike Tacx's own signal, there's no way to give the rider's weight.
    static func slope(_ grade: Double, rolling: Double = TrainerRoad.rolling, drag: Double = TrainerRoad.drag) -> [UInt8] {
        let raw = UInt16(bitPattern: Int16(Int((grade * 10_000).rounded()).clamped(to: -4_000...4_000)))
        return [0x11, 0, 0, UInt8(raw & 0xFF), UInt8(raw >> 8),
                UInt8(Int((rolling * 10_000).rounded()).clamped(to: 0...255)), UInt8(Int((drag * 100).rounded()).clamped(to: 0...255))]
    }

    struct Answer: Equatable, Sendable {
        let command: UInt8
        let isDone: Bool
        /// Another app has control, or this one never took it.
        let needsControl: Bool

        init?(_ bytes: [UInt8]) {
            guard bytes.count >= 3, bytes[0] == 0x80 else { return nil }
            command = bytes[1]
            isDone = bytes[2] == 1
            needsControl = bytes[2] == 5
        }
    }

    /// Whether the machine says it can act out a road's slope. Nil when it doesn't say.
    static func takesSlope(features bytes: [UInt8]) -> Bool? {
        guard bytes.count >= 8 else { return nil }
        return bytes[5] & 0x20 != 0
    }
}

/// Watts from the cycling power service, for a trainer that offers nothing better.
enum CyclingPower {
    static let serviceUUID = "1818"
    static let measurementUUID = "2A63"

    static func watts(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 4 else { return nil }
        return Int(Int16(bitPattern: UInt16(bytes[2]) | UInt16(bytes[3]) << 8))
    }
}
