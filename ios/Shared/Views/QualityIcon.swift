import SwiftUI

extension QualitySymbol {
    /// The one place that turns a symbol's name into an image. The water's is our own symbol, in
    /// `Symbols.xcassets`, which every target that compiles `Shared` includes. The air's is Apple's.
    static func image(_ symbol: String) -> Image { symbol == water ? Image(symbol) : Image(systemName: symbol) }
}

extension BeachWarning {
    /// "Unsafe" is about the water, so where it has an icon, it's the water quality's. Nil for a
    /// closed beach or a status the app doesn't know: their cause may be something else, so they
    /// keep a warning triangle or a circle.
    var symbol: String? {
        switch self { case .posted, .discharge: QualitySymbol.water; case .closed, .other: nil }
    }
}

/// A beach warning's icon in a line of text: the water quality's, or else a warning triangle.
struct WarningIcon: View {
    let warning: BeachWarning
    /// Nil on the lock screen, where the system tints everything.
    var color: Color?
    var body: some View {
        Group {
            if let symbol = warning.symbol {
                QualitySymbol.image(symbol).fontWeight(.heavy)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
            }
        }
        .imageScale(.small).foregroundStyle(color ?? .primary).accessibilityHidden(true)
    }
}

/// The air or water quality's icon, in its status's color. VoiceOver skips it, as the value beside
/// it says more. Only for quality: never for a temperature or the wind. The color is never the only
/// sign: a value or a word is always beside it. The Live tab's summary is sentences, so it has no icons.
struct QualityIcon: View {
    let symbol: String
    let color: Color
    var body: some View {
        QualitySymbol.image(symbol).imageScale(.small).fontWeight(.heavy).foregroundStyle(color).accessibilityHidden(true)
    }
}

extension QualityBand.Shown {
    /// A sample that passed is green only while the city says the beach is safe.
    func color(safe: Bool) -> Color {
        switch verdict { case .poor: Palette.red; case .caution: Palette.amber; case .stale: Palette.secondary; case .passed: safe ? Palette.green : Palette.primary }
    }
}

extension Glance {
    /// VoiceOver's "Air quality index 38, good".
    var aqiSpoken: String? { aqi.map { "Air quality index \($0), \(AirQualityCategory(aqi: Double($0)).name.lowercased())" } }

    /// VoiceOver's "Water quality 52 MPN, good". Without "good" unless the city says the beach is
    /// safe, and nil during a beach warning, which takes its place.
    var qualitySpoken: String? {
        warning == nil ? quality.map { "Water quality \($0.value.replacingOccurrences(of: "<", with: "under ")) MPN\($0.verdict == .poor ? ", poor" : isGood ? ", good" : "")" } : nil
    }
}
