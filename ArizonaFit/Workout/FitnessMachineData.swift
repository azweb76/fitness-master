import Foundation

/// Metrics from the Bluetooth Fitness Machine Service.
struct FitnessMachineData: Equatable {
    var speedKilometersPerHour: Double?
    var cadenceRPM: Double?
    var strokesPerMinute: Double?
    var paceSecondsPer500Meters: Int?
    var distanceMeters: Int?
    var powerWatts: Int?
    var energyKilocalories: Int?

    mutating func merge(_ metrics: FitnessMachineData) {
        speedKilometersPerHour = metrics.speedKilometersPerHour ?? speedKilometersPerHour
        cadenceRPM = metrics.cadenceRPM ?? cadenceRPM
        strokesPerMinute = metrics.strokesPerMinute ?? strokesPerMinute
        paceSecondsPer500Meters = metrics.paceSecondsPer500Meters ?? paceSecondsPer500Meters
        distanceMeters = metrics.distanceMeters ?? distanceMeters
        powerWatts = metrics.powerWatts ?? powerWatts
        energyKilocalories = metrics.energyKilocalories ?? energyKilocalories
    }

    struct Packet {
        let hasMoreData: Bool
        let metrics: FitnessMachineData

        init?(_ data: Data, machine: RogueEchoMachine) {
            let bytes = Array(data)
            guard bytes.count >= 2 else { return nil }
            let flags = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
            hasMoreData = flags & 1 != 0

            var offset = 2
            func read(_ count: Int) -> Int? {
                guard offset + count <= bytes.count else { return nil }
                var value = 0
                for index in 0..<count {
                    value |= Int(bytes[offset + index]) << (index * 8)
                }
                offset += count
                return value
            }

            var metrics = FitnessMachineData()
            if !hasMoreData {
                if machine == .bike {
                    guard let speed = read(2) else { return nil }
                    metrics.speedKilometersPerHour = Double(speed) / 100
                } else {
                    guard let strokeRate = read(1), read(2) != nil else { return nil }
                    metrics.strokesPerMinute = Double(strokeRate) / 2
                }
            }

            // The optional fields follow flag order. Expended energy carries three values.
            let fieldWidths = machine == .bike
                ? [2, 2, 2, 3, 2, 2, 2, 5, 1, 1, 2, 2]
                : [1, 3, 2, 2, 2, 2, 2, 5, 1, 1, 2, 2]
            for (index, width) in fieldWidths.enumerated() {
                let bit = index + 1
                guard flags & (1 << bit) != 0 else { continue }
                guard let value = read(width) else { return nil }
                if bit == 8 {
                    let totalEnergy = value & 0xFFFF
                    if totalEnergy != 0xFFFF { metrics.energyKilocalories = totalEnergy }
                } else if machine == .bike {
                    switch bit {
                    case 2: metrics.cadenceRPM = Double(value) / 2
                    case 4: metrics.distanceMeters = value
                    case 6: metrics.powerWatts = Int(Int16(bitPattern: UInt16(value)))
                    default: break
                    }
                } else {
                    switch bit {
                    case 2: metrics.distanceMeters = value
                    case 3: metrics.paceSecondsPer500Meters = value
                    case 5: metrics.powerWatts = Int(Int16(bitPattern: UInt16(value)))
                    default: break
                    }
                }
            }
            self.metrics = metrics
        }
    }
}

struct FitnessMachineReading: Equatable {
    let metrics: FitnessMachineData
    let date: Date
}

struct FitnessMachineRecorder {
    private(set) var summary: FitnessMachineSummary?
    private var previous: FitnessMachineReading?

    init(summary: FitnessMachineSummary? = nil) { self.summary = summary }

    mutating func breakContinuity() { previous = nil }

    mutating func record(_ reading: FitnessMachineReading) {
        let metrics = reading.metrics
        var totals = summary ?? FitnessMachineSummary()
        if let previous, reading.date.timeIntervalSince(previous.date) <= 5 {
            if let current = metrics.distanceMeters, let last = previous.metrics.distanceMeters, current >= last {
                totals.distanceMeters = (totals.distanceMeters ?? 0) + current - last
            }
            if let current = metrics.energyKilocalories, let last = previous.metrics.energyKilocalories, current >= last {
                totals.energyKilocalories = (totals.energyKilocalories ?? 0) + current - last
            }
        }
        if let watts = metrics.powerWatts, watts >= 0 {
            totals.peakPowerWatts = max(totals.peakPowerWatts ?? 0, watts)
        }
        if totals != FitnessMachineSummary() { summary = totals }
        previous = reading
    }
}
