import SwiftUI

/// The symbols for water and air quality. Change one here and it changes everywhere.
enum QualitySymbol {
    static let water = "water.quality"
    static let air = "aqi.medium"
}

/// The water quality over the air quality, for the watch's small complication.
struct WaterAir: Equatable {
    struct Half: Equatable {
        /// Nil shows as a gray dash: there's no data, or it's too old.
        var text: String?
        var color: Color = Palette.secondary
        /// Bad results fill their half, so they stand out on faces with one color too.
        var bad = false
        /// "Posted" or "Unsafe" stands in for the water's number.
        var warning = false
    }

    var water = Half()
    var air = Half()

    /// The city samples about once a week, so an older one isn't news.
    static let oldestSample = 10

    init(_ g: Glance) {
        if let warning = g.warning, let color = g.qualityColor {
            // "Discharge" doesn't fit.
            water = Half(text: warning == .posted ? "Posted" : "Unsafe", color: color, bad: true, warning: true)
        } else if let q = g.quality, let color = g.qualityColor, let days = Parsers.daysAgo(q.date, now: g.time), days <= Self.oldestSample {
            water = Half(text: Self.short(q.value), color: color, bad: q.over)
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
        let w = WaterAir(g)
        let water = g.warning.map { "Beach warning: \($0.name)" } ?? (w.water.text == nil ? "No recent water quality" : "Water quality \(g.qualityText ?? "")")
        return [water, g.aqi.map { "AQI \($0)" } ?? "No air quality"].joined(separator: ", ")
    }
}
