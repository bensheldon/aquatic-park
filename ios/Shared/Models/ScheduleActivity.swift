import ActivityKit
import Foundation

/// The conditions predicted for a swim's start, in a form a Live Activity can carry. Each value
/// is nil where the data doesn't reach the swim yet.
struct ScheduleConditions: Codable, Hashable {
    var speedText: String?
    /// "Building flood", "Max ebb", "Slack".
    var kind: String?
    /// 1 floods, -1 ebbs, 0 slack or unknown.
    var direction = 0
    var tilt = 0.0
    var length = 1.0
    /// "Slack 3:40 pm"
    var next: String?
    var waterTempF: Double?
    var windKt: Int?
    var windFrom: String?
    var windArrow: String?
    /// A small craft advisory is in effect. Optional, so activities from before it was added still decode.
    var advisory: Bool?
    var fahrenheit = true
    /// The beach warning, as the app last knew it (optional, so activities from build 37 and
    /// earlier still decode).
    var warning: BeachWarning?
    /// The day of the city's status, and its age when the app last updated this. The view counts
    /// the age itself each time it's drawn; saving it too makes a new day an update. Optional,
    /// so activities from build 38 and earlier still decode.
    var warningDate: String?
    var warningDays: Int?
    /// The time these conditions are for: the swim's start, or after it starts, when the app
    /// last updated them.
    var time = Date.distantPast

    init(_ g: Glance, fahrenheit: Bool, statusDate: String? = nil) {
        speedText = g.speedText; kind = g.kind; direction = g.direction; tilt = g.tilt; length = g.length
        next = g.nextText; waterTempF = g.waterTempF; windKt = g.windKt; windFrom = g.windFrom; windArrow = g.windArrow
        self.fahrenheit = fahrenheit
        warning = g.warning
        advisory = g.advisory
        if warning != nil { warningDate = statusDate; warningDays = g.beach.days }
        time = g.time
    }

    /// The beach warning with its age at `now`. Without an age in activities from build 38 and earlier.
    func beach(now: Date) -> BeachStatus {
        BeachStatus(warning: warning, days: Parsers.daysAgo(warningDate, now: now) ?? warningDays)
    }

    /// A beach warning takes the advisory's place.
    var showsAdvisory: Bool { advisory == true && warning == nil }

    /// The data reaches the swim: the current is a prediction, so it's the one that counts.
    var covered: Bool { speedText != nil }
    /// "building ebb" or "slack", to follow the speed.
    var kindAfterSpeed: String? { speedText == nil ? nil : kind?.lowercased() }

    /// "Forecast 58°F" while the swim is still ahead, otherwise "58°F".
    func waterText(ahead: Bool) -> String? {
        waterTempF.map { (ahead ? "Forecast " : "") + Temperature.degrees($0, fahrenheit: fahrenheit) }
    }

    /// "12 kt NW ↘"
    var windText: String? { windKt.map { [String($0) + " kt", windFrom, windArrow].compactMap { $0 }.joined(separator: " ") } }
    /// "12 kt ↘", where there's little room.
    var shortWindText: String? { windKt.map { [String($0) + " kt", windArrow].compactMap { $0 }.joined(separator: " ") } }
}

/// A Live Activity for one swim: its own, or its preparation (see `SchedulePlanner`).
// Kept as "Swim" (not "Schedule"): iOS identifies running Live Activities by this type, so
// renaming it would orphan the ones builds 32 to 34 started.
struct SwimActivityAttributes: ActivityAttributes {
    typealias ContentState = ScheduleConditions
    /// `ScheduleAlert.id`, so the app can find the activity it asked for.
    var occurrenceID: String
    var label: String
    var start: Date
    /// It appears on a day before the swim's, so it shows the swim's day ("Tue 6:30 am").
    var prep = false
    /// "Now" rather than "Scheduled" (optional, so activities from build 34 still decode).
    var current: Bool?
    /// When it appears, for "Now"'s time before it's first updated.
    var appears: Date?

    /// "Tue": the swim's day, as a preparation shows it.
    static func day(_ t: Date) -> String { dayFormatter.string(from: t) }
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEE"; return f
    }()

    /// "6:30 am", or "Tue 6:30 am" for a preparation.
    var timeText: String { prep ? "\(Self.day(start)) \(Glance.clock(start))" : Glance.clock(start) }
}
