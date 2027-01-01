import Foundation

/// Decides which sheet a screen shows, one at a time. Asking for a sheet while another is opening or closing makes
/// the system refuse it, which can leave the screen believing a sheet is up when nothing is. So a request made while
/// one is opening is ignored, one made while it closes waits its turn, and a sheet that never appeared is replaced.
struct SheetQueue<Sheet: Equatable>: Equatable {
    /// Longer than a sheet takes to open or close. After this, a tap that reaches the screen means no sheet covers it.
    static var settleSeconds: TimeInterval { 1 }

    /// Every request is a new one to the system, so asking again for a sheet that never appeared still opens it.
    struct Request: Identifiable, Equatable {
        let id: Int
        let sheet: Sheet
    }

    private(set) var request: Request?
    var shown: Sheet? { request?.sheet }
    private var requests = 0
    private var waiting: Sheet?
    private var isClosing = false
    private var changedAt = Date.distantPast

    init() {}

    mutating func show(_ sheet: Sheet, at now: Date) {
        let settled = now.timeIntervalSince(changedAt) >= Self.settleSeconds || now < changedAt
        if settled || (shown == nil && !isClosing) {
            open(sheet, at: now)
        } else if isClosing {
            waiting = sheet
        }
    }

    mutating func close(at now: Date) {
        guard shown != nil else { return }
        request = nil
        isClosing = true
        changedAt = now
    }

    /// The sheet has left the screen, so one that was asked for meanwhile can open.
    mutating func didClose(at now: Date) {
        guard shown == nil else { return }
        isClosing = false
        guard let next = waiting else { return }
        open(next, at: now)
    }

    /// Closes this sheet, or forgets it if it was waiting.
    mutating func drop(_ sheet: Sheet, at now: Date) {
        if waiting == sheet { waiting = nil }
        if shown == sheet { close(at: now) }
    }

    private mutating func open(_ sheet: Sheet, at now: Date) {
        requests += 1
        request = Request(id: requests, sheet: sheet)
        waiting = nil
        isClosing = false
        changedAt = now
    }
}
