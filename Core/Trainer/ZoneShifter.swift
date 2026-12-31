import Foundation

/// Shifts for you, so that your heart rate settles in a zone and stays there.
///
/// The heart follows the legs by most of a minute. So it goes by where your heart rate is heading, shifts one gear at a
/// time, and then waits to see what that did. Going easier comes sooner than going harder.
struct ZoneShifter: Sendable {
    enum Status: Hashable, Sendable {
        /// No heart rate, or none lately. It never shifts on an old number.
        case noHeartRate
        case notPedaling
        /// Turning the pedals so slowly that a harder gear would only grind.
        case slowPedals
        case below, inZone, above
    }

    /// A reading older than this says nothing about now.
    static let staleAfter = HeartRateRelay.patience
    /// How far ahead it looks, in seconds, and the most it lets that count for, in beats.
    static let ahead = 35.0, mostAhead = 25.0
    /// The slowest cadence that takes a harder gear.
    static let leastCadence = 55.0

    let zone: HeartRateRange
    private(set) var status = Status.noHeartRate
    /// Seconds with a heart rate since it first reached the zone, and how many of them were in it.
    private(set) var measuredSeconds: TimeInterval = 0
    private(set) var zoneSeconds: TimeInterval = 0
    /// Shifts it made.
    private(set) var shifts = 0
    /// The hardest gear it may use. After you go easier yourself it stays there, until you go harder yourself.
    private(set) var ceiling = VirtualGears.count

    private var last: HeartRateSample?
    private var slow = 0.0
    private var trend = 0.0
    /// Seconds until it may go easier again, and harder.
    private var easierWait: TimeInterval = 8
    private var harderWait: TimeInterval = 40

    init(zone: HeartRateRange) { self.zone = zone }

    /// The part of the time in the zone, once there's a minute to go by.
    var share: Double? { measuredSeconds >= 60 ? zoneSeconds / measuredSeconds : nil }

    /// You shifted yourself. That counts: it waits before the next one, and doesn't go back to a gear you left for an easier one.
    mutating func tookOver(_ shift: Shift, gear: Int) {
        easierWait = max(easierWait, 20)
        harderWait = 45
        ceiling = shift == .easier ? gear : VirtualGears.count
    }

    /// Call this a few times a second. Returns a shift when it's time for one.
    mutating func step(_ dt: TimeInterval, heartRate: HeartRateSample?, cadence: Double, gear: Int, now: Date) -> Shift? {
        guard let heartRate, now.timeIntervalSince(heartRate.date) <= Self.staleAfter else {
            // After a gap it looks for a while before it does anything.
            last = nil
            easierWait = max(easierWait, 8)
            harderWait = max(harderWait, 25)
            status = .noHeartRate
            return nil
        }
        take(heartRate)
        let side = zone.status(slow, margin: 0)
        guard cadence >= 20 else {
            // Standing still makes a heart rate drop, and that's no reason for a harder gear.
            harderWait = max(harderWait, 30)
            status = .notPedaling
            return nil
        }
        if side == .inZone || measuredSeconds > 0 {
            measuredSeconds += dt
            if zone.status(slow, margin: ZoneCoach.margin) == .inZone { zoneSeconds += dt }
        }
        status = side == .inZone ? .inZone : side == .above ? .above : cadence < Self.leastCadence ? .slowPedals : .below

        easierWait -= dt
        harderWait -= dt
        let low = Double(zone.low), high = Double(zone.high)
        let heading = slow + (trend * Self.ahead).clamped(to: -Self.mostAhead...Self.mostAhead)
        // Inside the zone it leaves small swings alone.
        if easierWait <= 0, heading > high + (side == .inZone ? 2 : -1) {
            let shift = go(.easier, gear)
            if heading > high + 10 { easierWait = 10 }
            return shift
        }
        if harderWait <= 0, heading < low + (side == .inZone ? -2 : 2), slow < (low + high) / 2, cadence >= Self.leastCadence, gear < ceiling { return go(.harder, gear) }
        return nil
    }

    private mutating func go(_ shift: Shift, _ gear: Int) -> Shift? {
        guard shift == .harder ? gear < VirtualGears.count : gear > 1 else { return nil }
        easierWait = 22
        harderWait = 45
        shifts += 1
        return shift
    }

    private mutating func take(_ sample: HeartRateSample) {
        guard let last else {
            self.last = sample
            slow = sample.bpm
            trend = 0
            return
        }
        let seconds = sample.date.timeIntervalSince(last.date)
        guard seconds > 0 else { return }
        self.last = sample
        let before = slow
        // One odd reading doesn't count for much.
        slow += (sample.bpm - slow) * (1 - exp(-seconds / 8))
        trend += ((slow - before) / seconds - trend) * (1 - exp(-seconds / 15))
    }
}
