import Foundation

/// The time the Digital Crown has turned to, in the watch app. At 0 it follows the clock. Turned
/// away, it stays at the time picked, however long the app is open (the same rule as `Scrub`).
struct CrownScrub: Equatable {
    /// How far the crown is from now, in hours.
    private(set) var hours: Double = 0
    /// Now, when the crown left 0.
    private var anchor: Date?

    static let step = 0.25

    /// After Back to now, the crown can keep moving for a moment, which would put the old time back.
    /// It's ignored until it has been still for `still` seconds, and for at most `longest`.
    static let still: TimeInterval = 0.25, longest: TimeInterval = 1
    private var ignoring: (since: Date, last: Date)?

    /// `at` is the real time.
    mutating func backToNow(at: Date = Date()) {
        hours = 0; anchor = nil
        ignoring = (at, at)
    }

    /// False if the turn was left over from before Back to now, so the crown should go back to 0.
    @discardableResult mutating func turn(to h: Double, now: Date, at: Date = Date()) -> Bool {
        if let i = ignoring {
            if at.timeIntervalSince(i.last) < Self.still, at.timeIntervalSince(i.since) < Self.longest {
                ignoring?.last = at
                return false
            }
            ignoring = nil
        }
        let snapped = (h / Self.step).rounded() * Self.step
        if snapped == 0 { anchor = nil } else if anchor == nil { anchor = now }
        hours = snapped
        return true
    }

    static func == (a: CrownScrub, b: CrownScrub) -> Bool { a.hours == b.hours && a.anchor == b.anchor }

    var traveling: Bool { anchor != nil }

    func time(now: Date) -> Date { anchor.map { $0 + hours * 3600 } ?? now }

    /// How far the crown can turn: 12 hours back, and ahead to where the current's data ends, at most 48.
    static func range(now: Date, dataEnd: Date?) -> ClosedRange<Double> {
        let ahead = dataEnd.map { ($0.timeIntervalSince(now) / 3600 / step).rounded(.down) * step } ?? 0
        return -12...min(48, max(0, ahead))
    }
}
