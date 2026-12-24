import Foundation

/// The city's warning for the beach, from the API's `cityStatus`: any status that isn't safe.
/// Live Activities save the raw values, so don't rename them.
enum BeachWarning: String, Codable, CaseIterable {
    case posted, discharge, closed
    /// A status this version of the app doesn't know. It still warns, without a reason.
    case other

    /// Nil when the status is safe, or when the city hasn't said.
    init?(status: String?) {
        switch BeachStatus.normalized(status) {
        case nil, "safe": return nil
        case let status?: self = status == "other" ? .other : BeachWarning(rawValue: status) ?? .other
        }
    }

    /// "Unsafe", where there's little room.
    var short: String {
        switch self { case .posted, .discharge: "Unsafe"; case .closed: "Closed"; case .other: "Warning" }
    }

    /// "Unsafe: ‘No Swimming’ signs", for a row or a list.
    var name: String {
        switch self {
        case .posted: "Unsafe: ‘No Swimming’ signs"
        case .discharge: "Unsafe: sewage discharge"
        case .closed, .other: short
        }
    }

    /// "Beach warning: Unsafe, ‘No Swimming’ signs posted", for a sentence and for VoiceOver.
    var sentence: String {
        switch self {
        case .posted: "Beach warning: Unsafe, ‘No Swimming’ signs posted"
        case .discharge: "Beach warning: Unsafe, sewage discharge"
        case .closed: "Beach warning: Closed"
        case .other: "Beach warning"
        }
    }
}

/// What the city's status says about the beach at one time.
struct BeachStatus: Equatable {
    /// In effect from the status's day in San Francisco until a newer status replaces it.
    var warning: BeachWarning?
    /// How many days old the status is. Nil without a date.
    var days: Int?
    /// The city says the beach is safe, and said so today or yesterday. Only then can a sample
    /// that passed be called good or be green.
    var safe = false

    /// The city posts a status every day, so one from before yesterday is old.
    static let freshDays = 1

    init(warning: BeachWarning? = nil, days: Int? = nil, safe: Bool = false) {
        self.warning = warning; self.days = days; self.safe = safe
    }

    /// `now`: for a time still ahead, the status's age counts from now, not from that time.
    init(status: String?, date: String?, at time: Date, now: Date) {
        days = Parsers.daysAgo(date, now: min(time, now))
        // Dates are yyyy-MM-dd, so they compare as text.
        let started = date.map { $0.prefix(10) <= DayFeed.date(of: time) } ?? true
        warning = started ? BeachWarning(status: status) : nil
        safe = Self.normalized(status) == "safe" && days.map { $0 <= Self.freshDays } == true
    }

    /// Nil where the city hasn't said: no status, "unknown" or "not sampled".
    static func normalized(_ status: String?) -> String? {
        let s = (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["", "unknown", "not sampled"].contains(s) ? nil : s
    }

    /// "today" or "2d ago", where there's little room.
    static func shortAge(_ days: Int?) -> String? { days.map { $0 <= 0 ? "today" : "\($0)d ago" } }

    /// "as of today" or "as of 2 days ago": how fresh the status is, not how long it's been unsafe.
    static func asOf(_ days: Int?) -> String? {
        days.map { $0 <= 0 ? "as of today" : "as of \($0)\u{00A0}day\($0 == 1 ? "" : "s") ago" }
    }

    /// "Beach warning: Unsafe, sewage discharge, as of today", also what VoiceOver says.
    var sentence: String? { warning.map { [$0.sentence, Self.asOf(days)].compactMap { $0 }.joined(separator: ", ") } }
    /// "Unsafe: sewage discharge, as of today"
    var listText: String? { warning.map { [$0.name, Self.asOf(days)].compactMap { $0 }.joined(separator: ", ") } }
    /// "Unsafe · today", for a widget's or the watch's row. The lock screen's line joins with a comma.
    func shortText(separator: String = " · ") -> String? {
        warning.map { [$0.short, Self.shortAge(days)].compactMap { $0 }.joined(separator: separator) }
    }
}
