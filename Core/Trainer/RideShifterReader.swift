import Foundation

/// Reads the buttons of the Zwift Ride's handlebar. The protocol isn't published by Zwift: it's what other riders worked
/// out, so a firmware update can change it. The left side passes on the right side's buttons too.
struct RideShifterReader: Sendable {
    enum Side: Hashable, Sendable {
        case left, right
    }

    static let services = ["00000001-19CA-4651-86E5-FA29DCDD09D1", "FC82"]
    /// Button messages arrive here.
    static let buttonsUUID = "00000002-19CA-4651-86E5-FA29DCDD09D1"
    /// The hello is written here.
    static let commandUUID = "00000003-19CA-4651-86E5-FA29DCDD09D1"
    /// The answer to it comes back here.
    static let answerUUID = "00000004-19CA-4651-86E5-FA29DCDD09D1"
    /// Until it hears this, the handlebar sends nothing. Newer firmware can want two more bytes.
    static let hellos: [[UInt8]] = [Array("RideOn".utf8), Array("RideOn".utf8) + [2, 3]]

    /// Makes the handlebar vibrate. The last byte picks one of its patterns, a short one.
    static let buzz: [UInt8] = [0x12, 0x12, 0x08, 0x0A, 0x06, 0x08, 0x02, 0x10, 0x00, 0x18, 0x20]

    /// Two buttons on each side. Left is easier and right is harder.
    static let easier: UInt32 = 0x0100 | 0x0200
    static let harder: UInt32 = 0x1000 | 0x2000

    /// The buttons that are down now, one bit each.
    private(set) var held: UInt32 = 0

    /// Which half of the handlebar an advertisement comes from. Nil for anything else, Zwift's other controllers included.
    static func side(manufacturerData bytes: [UInt8]) -> Side? {
        guard bytes.count >= 3, bytes[0] == 0x4A, bytes[1] == 0x09 else { return nil }
        return switch bytes[2] {
        case 7: .right
        case 8: .left
        default: nil
        }
    }

    static func isHello(_ bytes: [UInt8]) -> Bool { bytes.starts(with: hellos[0]) }

    /// The buttons down in a key message. Nil for any other message.
    static func heldButtons(_ bytes: [UInt8]) -> UInt32? {
        guard bytes.first == 0x23 else { return nil }
        var index = 1
        func number() -> UInt64? {
            var value: UInt64 = 0, shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                let byte = bytes[index]
                index += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return value }
                shift += 7
            }
            return nil
        }
        while let tag = number() {
            switch tag & 7 {
            case 0:
                guard let value = number() else { return nil }
                // On the wire a button that's down is 0.
                if tag >> 3 == 1 { return ~UInt32(truncatingIfNeeded: value) }
            case 2:
                guard let length = number(), length <= UInt64(bytes.count - index) else { return nil }
                index += Int(length)
            default:
                return nil
            }
        }
        return nil
    }

    /// The shifts this message starts: one for each press, however long the button is held.
    mutating func take(_ bytes: [UInt8]) -> [Shift] {
        guard let now = Self.heldButtons(bytes) else { return [] }
        let pressed = now & ~held
        held = now
        var shifts: [Shift] = []
        for bit in 0..<32 where pressed & (1 << UInt32(bit)) != 0 {
            if Self.easier & (1 << UInt32(bit)) != 0 { shifts.append(.easier) }
            if Self.harder & (1 << UInt32(bit)) != 0 { shifts.append(.harder) }
        }
        return shifts
    }
}
