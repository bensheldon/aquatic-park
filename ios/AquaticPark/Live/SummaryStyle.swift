import SwiftUI

/// Colors for the summary's text, matching the rest of the app: the sentence in the secondary
/// color, and each value in its data color (flood blue, ebb green,
/// wind, air and water temperature, water quality, AQI).
enum SummaryStyle {
    private static let nb = "\u{00A0}"

    /// `caution`: the water quality is at Surfrider's caution level.
    static func styled(_ text: String, caution: Bool = false, size: CGFloat = 15) -> AttributedString {
        var a = AttributedString(text)
        a.foregroundColor = Palette.secondary
        func paint(_ pattern: String, _ color: (String) -> Color) {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return }
            for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                // The value is group 1 if there is one, else the whole match. Other groups are (?:…).
                let r = m.numberOfRanges > 1 ? m.range(at: 1) : m.range
                guard let sr = Range(r, in: text), let lo = AttributedString.Index(sr.lowerBound, within: a),
                      let hi = AttributedString.Index(sr.upperBound, within: a) else { continue }
                a[lo..<hi].foregroundColor = color(String(text[sr]))
                a[lo..<hi].font = .system(size: size, weight: .semibold)
            }
        }
        let kt = "[0-9.]+\(nb)kt"
        // An event's time goes with it: "slack at 8:42 pm", "max ebb of 1.9 kt at 10:32 am". The
        // "Next …" sentence after it stays plain.
        let at = "(?: at (?:tomorrow at |[A-Z][a-z]+ at )?[0-9]{1,2}:[0-9]{2}\(nb)(?:am|pm))?"
        // The current: its direction word and speed in flood blue or ebb green.
        paint("(flooding at \(kt)|max flood of \(kt)\(at)|turning to flood)", { _ in Palette.flood })
        paint("(ebbing at \(kt)|max ebb of \(kt)\(at)|turning to ebb)", { _ in Palette.ebb })
        paint("(?<!Next )(slack\(at))", { _ in Palette.primary })
        // Wind now; the change later in the sentence stays plain.
        paint("Wind is ([0-9]+\(nb)kt(?: out of the [A-Z]+\(nb).)?)", { _ in Palette.wind })
        paint("gusting to ([0-9]+\(nb)kt)", { _ in Palette.wind })
        paint("(\(SmallCraftAdvisory.name))", { _ in Palette.amber })
        // Temperatures.
        paint("[Ww]ater temperature is ([0-9.]+°[FC])", { _ in Palette.waterTemp })
        paint("[Aa]ir temperature is ([0-9.]+°[FC])", { _ in Palette.tempLabel })
        // The sky, in the primary color: "Weather is partly cloudy, …".
        paint("Weather is ([^,.]+)", { _ in Palette.primary })
        // Rain: "rain expected tomorrow", or just "rain" in "with rain until 4:00 pm".
        paint("(rain expected(?: (?:from )?(?:tomorrow|[A-Z][a-z]+day))?|rain(?= until))", { _ in Palette.rainLabel })
        // A beach warning, in its status color.
        for w in BeachWarning.allCases { paint("^(\(w.sentence))(?:, as of [^.]+)?\\.$", { _ in w.color }) }
        // Water quality: green when good, red when poor, amber at the caution level, and otherwise plain.
        paint("Water quality is ((?:under )?[0-9.]+\(nb)MPN)", { _ in caution ? Palette.amber : Palette.primary })
        paint("(good at [^,]+MPN)", { _ in Palette.green })
        paint("(poor at [^,]+MPN)", { _ in Palette.red })
        // AQI in its category's color.
        paint("((?:(?:good|moderate|unhealthy[a-z ]*|very unhealthy|hazardous) at )?AQI\(nb)[0-9]+)", { v in
            let n = Double(v.components(separatedBy: nb).last ?? "") ?? 0
            return Palette.aqi(AirQualityCategory(aqi: n))
        })
        return a
    }
}
