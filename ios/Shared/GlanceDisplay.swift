import SwiftUI

/// A value after a small circle in its status color: the water quality's green or red, or the
/// AQI's EPA color. The value stays in the value color.
struct Dotted: View {
    let text: String
    let dot: Color?
    /// The "<"'s size, to suit the text around it.
    var lessThanSize: CGFloat = 9
    /// A symbol in the status color, in place of the circle.
    var symbol: String?
    init(_ text: String, dot: Color?, lessThanSize: CGFloat = 9, symbol: String? = nil) {
        self.text = text; self.dot = dot; self.lessThanSize = lessThanSize; self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 3) {
            if let dot {
                if let symbol { QualitySymbol.image(symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(dot) }
                else { Circle().fill(dot).frame(width: 7, height: 7) }
            }
            label.foregroundStyle(Palette.primary)
        }
    }

    /// "<10" with a smaller "<", so the number stands out.
    private var label: Text {
        guard text.hasPrefix("<") else { return Text(text) }
        return Text("<").font(.system(size: lessThanSize, weight: .semibold)).baselineOffset(lessThanSize / 6) + Text(text.dropFirst())
    }
}

extension [Point] {
    static var sampleTide: [Point] {
        let now = Date.now
        return Parsers.curveFromHiLo([Event(t: now - 4 * 3600, type: "L", v: 0.5), Event(t: now + 2.5 * 3600, type: "H", v: 5.6),
                                      Event(t: now + 9 * 3600, type: "L", v: 1.2)])
    }
}

extension Glance {
    /// Shown in the widget gallery, and before the app has saved any data.
    static var sample: Glance {
        let now = Date.now
        var g = Glance(at: now, feeds: ParsedFeeds())
        g.current = 1.3; g.kind = "Building flood"; g.tilt = 30; g.length = 0.8
        g.next = Event(t: now + 5400, type: "flood", v: 2.1)
        g.tide = 4.2; g.tideRising = true; g.nextTide = Event(t: now + 9000, type: "H", v: 5.6)
        g.beach = BeachStatus(days: 0, safe: true)
        g.quality = CitySample(value: "10", date: "2026-01-01", over: false); g.waterTempF = 56.5; g.airTempF = 61; g.windKt = 12; g.aqi = 38; g.windFrom = "WNW"
        return g
    }

    var currentColor: Color {
        switch direction { case 1: Palette.flood; case -1: Palette.ebb; default: Palette.primary }
    }

    /// "2.3 kt building ebb", or "Slack". The kind follows the speed, so it's lowercase.
    var nowText: String {
        guard let speed = speedText, let kind else { return "" }
        return direction == 0 ? kind : "\(speed) \(kind.lowercased())"
    }

    /// "2.3 kt", or "No data", on the rectangular lock screen widget.
    var speedOrNoData: String { speedText ?? "No data" }

    /// "building ebb" or "slack", to follow the speed. Nil without a speed.
    var kindAfterSpeed: String? { speedText == nil ? nil : kind?.lowercased() }

    /// "4.2 ft rising"
    var tideText: String? {
        tide.map { String(format: "%.1f ft", $0) + (tideRising.map { $0 ? " rising" : " falling" } ?? "") }
    }

    var aqiColor: Color? { aqi.map { Palette.aqi(AirQualityCategory(aqi: Double($0))) } }

    /// The beach warning's color while there is one, or the water quality sample's. A sample that
    /// passed is green only while the city says the beach is safe.
    var qualityColor: Color? {
        if let warning { return warning.color }
        return quality.map { $0.over ? Palette.red : beach.safe ? Palette.green : Palette.primary }
    }

    /// What VoiceOver says, with any beach warning first.
    var accessibilitySummary: String {
        let warning = beach.sentence
        guard let speed = speedText else { return [warning, "No current data"].compactMap { $0 }.joined(separator: ", ") }
        return [warning, direction == 0 ? "Slack" : "\(kind ?? "") at \(speed)", nextText.map { "next: \($0)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

extension BeachWarning {
    /// Red where the city found sewage or closed the beach, otherwise amber.
    var color: Color {
        switch self { case .posted, .other: Palette.amber; case .discharge, .closed: Palette.red }
    }
}

extension Event {
    /// The color of a current event's label, speed and time: green for ebb, blue for flood. Slack is neither.
    var color: Color {
        switch type { case "flood": Palette.flood; case "ebb": Palette.ebb; default: Palette.primary }
    }
}
