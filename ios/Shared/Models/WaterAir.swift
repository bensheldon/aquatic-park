import SwiftUI

/// The symbols for water and air quality. Change one here and it changes everywhere.
enum QualitySymbol {
    static let water = "water.quality"
    static let air = "aqi.medium"
}

/// The water and air quality, for the watch's small complication and the rectangular lock screen widget.
struct WaterAir: Equatable {
    struct Half: Equatable {
        /// Nil shows as a gray dash: there's no data, or the sample is too old to go by.
        var text: String?
        var color: Color = Palette.secondary
        /// Bad results fill their half, so they stand out on faces with one color too.
        var bad = false
        /// A beach warning: "Unsafe" or "Closed" stands in for the water's number.
        var warning = false
        /// "3d ago" or "today": how old the water's sample or beach warning is. The air has none.
        var age: String?

        /// "31 · 3d ago", "Unsafe · today" or "– 16d ago", on one line.
        var line: String { [text ?? "–", age].compactMap { $0 }.joined(separator: text == nil ? " " : " · ") }
    }

    var water = Half()
    var air = Half()
    /// False when there's nothing to say about either, not even an old sample's age.
    var hasData: Bool { water != Half() || air != Half() }

    /// The city samples about once a week, so an older one isn't news.
    static let oldestSample = 10

    init(_ g: Glance) {
        if let warning = g.warning {
            // The same word for signs and sewage. The color, and VoiceOver, say which it is.
            water = Half(text: warning.short, color: warning.color, bad: true, warning: true, age: BeachStatus.shortAge(g.beach.days))
        } else if let q = g.quality, let color = g.qualityColor, let days = Parsers.daysAgo(q.date, now: g.time) {
            let age = BeachStatus.shortAge(days)
            water = days > Self.oldestSample ? Half(age: age) : Half(text: Self.short(q.value), color: color, bad: q.verdict == .poor, age: age)
        }
        if let aqi = g.aqi, let color = g.aqiColor { air = Half(text: "\(aqi)", color: color, bad: aqi > 100) }
    }

    /// The count, with 5 digits or more in thousands so it fits: ">24196" is ">24k".
    static func short(_ value: String) -> String {
        let digits = value.filter(\.isNumber)
        guard digits.count > 4, let n = Int(digits) else { return value }
        return value.prefix { !$0.isNumber } + "\(n / 1000)k"
    }

    /// What VoiceOver says.
    static func spoken(_ g: Glance) -> String {
        [g.beach.sentence ?? spokenSample(g) ?? "No water quality", g.aqiSpoken ?? "No air quality"].joined(separator: ", ")
    }

    /// "Water quality 52 MPN, good, sampled 3 days ago", or only the age of one that's too old.
    private static func spokenSample(_ g: Glance) -> String? {
        guard let q = g.quality, let good = g.qualitySpoken, let days = Parsers.daysAgo(q.date, now: g.time) else { return nil }
        let sampled = days <= 0 ? "sampled today" : "sampled \(days) day\(days == 1 ? "" : "s") ago"
        return days > oldestSample ? "No recent water quality, last \(sampled)" : "\(good), \(sampled)"
    }
}

extension Glance {
    /// The current, then the water and air quality, for VoiceOver. Any beach warning comes first, and only once.
    var spokenWithWaterAir: String {
        [accessibilitySummary, warning == nil ? WaterAir.spoken(self) : aqiSpoken ?? "No air quality"].joined(separator: ", ")
    }
}
