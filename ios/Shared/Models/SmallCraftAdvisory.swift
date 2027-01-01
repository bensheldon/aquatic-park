import Foundation

/// A small craft advisory for the bay, from the API's `marineAlerts`.
struct SmallCraftAdvisory: Equatable, Sendable {
    var starts: Date
    var ends: Date

    static let name = "Small craft advisory"
    /// How far ahead an upcoming one shows.
    static let lookAhead: TimeInterval = 24 * 3600

    func isInEffect(at time: Date) -> Bool { starts <= time && time < ends }

    /// The one in effect at a time, or else the next to start within a day.
    static func shown(_ all: [SmallCraftAdvisory], at time: Date) -> SmallCraftAdvisory? {
        all.first { $0.isInEffect(at: time) }
            ?? all.filter { $0.starts > time && $0.starts <= time + lookAhead }.min { $0.starts < $1.starts }
    }

    /// "Until 9:00 PM", "From 3:00 PM" or, on another day than `time`, "From Fri 3:00 AM".
    func rowText(at time: Date) -> String {
        let t = isInEffect(at: time) ? ends : starts
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        return (isInEffect(at: time) ? "Until " : "From ") + (cal.isDate(t, inSameDayAs: time) ? Self.clock : Self.dayAndClock).string(from: t)
    }

    private static let clock = formatter("h:mm a"), dayAndClock = formatter("EEE h:mm a")
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = format; return f
    }
}
