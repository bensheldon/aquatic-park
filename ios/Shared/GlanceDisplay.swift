import SwiftUI

/// A value after a small circle in its status color: the water quality's green or red, or the
/// AQI's EPA color. The value stays in the value color.
struct Dotted: View {
    let text: String
    let dot: Color?
    /// The "<"'s size, to suit the text around it.
    var lessThanSize: CGFloat = 9
    init(_ text: String, dot: Color?, lessThanSize: CGFloat = 9) { self.text = text; self.dot = dot; self.lessThanSize = lessThanSize }

    var body: some View {
        HStack(spacing: 3) {
            if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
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

    var inlineText: String { inlineParts.map(\.text).joined(separator: " · ") }

    /// The current now, then the next event, each with its own color.
    var inlineParts: [(text: String, color: Color)] {
        guard let speed = speedText else { return [("Aquatic Park", Palette.primary)] }
        let current = direction == 0 ? "Slack" : "\(speed) \(direction > 0 ? "flood" : "ebb")"
        return [(current, currentColor)] + (nextText.map { [($0.lowercased(), next?.color ?? Palette.primary)] } ?? [])
    }

    /// "4.2 ft rising"
    var tideText: String? {
        tide.map { String(format: "%.1f ft", $0) + (tideRising.map { $0 ? " rising" : " falling" } ?? "") }
    }

    var aqiColor: Color? { aqi.map { Palette.aqi(AirQualityCategory(aqi: Double($0))) } }

    /// The beach warning's color while there is one, or the water quality sample's.
    var qualityColor: Color? {
        if let warning { return warning == .posted ? Palette.amber : Palette.red }
        return quality.map { $0.over ? Palette.red : Palette.green }
    }

    var accessibilitySummary: String {
        guard let speed = speedText else { return "No current data" }
        return [direction == 0 ? "Slack" : "\(kind ?? "") at \(speed)", nextText.map { "next: \($0)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

extension Event {
    /// The color of a current event's label, speed and time: green for ebb, blue for flood. Slack is neither.
    var color: Color {
        switch type { case "flood": Palette.flood; case "ebb": Palette.ebb; default: Palette.primary }
    }
}
