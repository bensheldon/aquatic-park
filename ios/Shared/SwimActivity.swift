import ActivityKit
import Foundation

/// The conditions predicted for a swim's start, in a form a Live Activity can carry. Each value
/// is nil where the data doesn't reach the swim yet.
struct SwimConditions: Codable, Hashable {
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
    var fahrenheit = true
    /// The time these conditions are for: the swim's start, or after it starts, when the app
    /// last updated them.
    var time = Date.distantPast

    init(_ g: Glance, fahrenheit: Bool) {
        speedText = g.speedText; kind = g.kind; direction = g.direction; tilt = g.tilt; length = g.length
        next = g.nextText; waterTempF = g.waterTempF; windKt = g.windKt; windFrom = g.windFrom; windArrow = g.windArrow
        self.fahrenheit = fahrenheit
        time = g.time
    }

    /// The data reaches the swim: the current is a prediction, so it's the one that counts.
    var covered: Bool { speedText != nil }

    /// "12 kt NW ↘"
    var windText: String? { windKt.map { [String($0) + " kt", windFrom, windArrow].compactMap { $0 }.joined(separator: " ") } }
}

/// A Live Activity for one swim: its own, or its preparation (see `SwimPlanner`).
struct SwimActivityAttributes: ActivityAttributes {
    typealias ContentState = SwimConditions
    /// `SwimAlert.id`, so the app can find the activity it asked for.
    var occurrenceID: String
    var label: String
    var start: Date
    /// A preparation, to decide whether to swim. It shows the swim's day, since it can come the
    /// day before.
    var prep = false

    /// "Tue": the swim's day, as a preparation shows it.
    static func day(_ t: Date) -> String { dayFormatter.string(from: t) }
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEE"; return f
    }()

    /// "6:30 am", or "Tue 6:30 am" for a preparation.
    var timeText: String { prep ? "\(Self.day(start)) \(Glance.clock(start))" : Glance.clock(start) }
}
