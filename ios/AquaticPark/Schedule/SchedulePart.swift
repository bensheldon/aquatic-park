import SwiftUI

/// One value in a schedule's line. The air and water quality have their icon in front, in the
/// status's color.
struct SchedulePart {
    var text: String
    var symbol: String?
    var color: Color?
    /// What VoiceOver says, if not the text.
    var spoken: String?

    /// The last word stays with the one before it, and the icon with its value, so a line never
    /// starts with only the wind's arrow.
    var styled: Text {
        var glued = text
        if let space = glued.lastIndex(of: " ") { glued.replaceSubrange(space...space, with: "\u{00A0}") }
        guard let symbol else { return Text(glued) }
        return Text("\(Text(QualitySymbol.image(symbol)).foregroundStyle(color ?? Palette.primary))\u{00A0}\(glued)")
    }
}

extension Glance {
    /// "Forecast water 58°F · Good · Wind 12 kt NW ↘ · AQI 38", with whatever the data covers. A
    /// beach warning takes the place of "Good" or "Poor". Without a recent status from the city, a
    /// sample that passed shows its count and age instead of "Good", and so does one at Surfrider's
    /// caution level or a stale one.
    func scheduleText(now: Date, fahrenheit: Bool) -> String {
        scheduleParts(now: now, fahrenheit: fahrenheit).map(\.text).joined(separator: " · ")
    }

    func scheduleParts(now: Date, fahrenheit: Bool) -> [SchedulePart] {
        [waterTempF.map { SchedulePart(text: (Scrub.isAhead(time, now: now) ? "Forecast water " : "Water ") + Temperature.degrees($0, fahrenheit: fahrenheit)) },
         beach.listText.map { SchedulePart(text: $0, spoken: beach.sentence) }
            ?? quality.map { SchedulePart(text: $0.verdict == .poor ? "Poor" : isGood ? "Good" : sampleText($0), symbol: QualitySymbol.water, color: qualityColor, spoken: qualitySpoken) },
         windKt.map { SchedulePart(text: "Wind " + [String($0) + " kt", windFrom, windArrow].compactMap { $0 }.joined(separator: " ")) },
         aqi.map { SchedulePart(text: "AQI \($0)", symbol: QualitySymbol.air, color: aqiColor, spoken: aqiSpoken) }].compactMap { $0 }
    }

    /// "52 MPN, 3d ago": the sample without a verdict, when it isn't poor and can't be called good.
    private func sampleText(_ q: QualityBand.Shown) -> String {
        ["\(q.value) MPN", BeachStatus.shortAge(sampleDays)].compactMap { $0 }.joined(separator: ", ")
    }

    /// Flood blue, ebb green, slack in the value color.
    var color: Color {
        switch direction { case 1: Palette.flood; case -1: Palette.ebb; default: Palette.primary }
    }
}
