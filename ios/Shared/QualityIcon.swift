import SwiftUI

extension QualitySymbol {
    /// The one place that turns a symbol's name into an image. The water's is our own symbol, in
    /// `Symbols.xcassets`, which every target that compiles `Shared` includes. The air's is Apple's.
    static func image(_ symbol: String) -> Image { symbol == water ? Image(symbol) : Image(systemName: symbol) }
}

/// The air or water quality's icon, in its status's color. VoiceOver skips it, as the value beside
/// it says more. Only for quality: never for a temperature or the wind.
struct QualityIcon: View {
    let symbol: String
    let color: Color
    var body: some View {
        QualitySymbol.image(symbol).imageScale(.small).fontWeight(.heavy).foregroundStyle(color).accessibilityHidden(true)
    }
}

extension Glance {
    /// VoiceOver's "Air quality index 38, good".
    var aqiSpoken: String? { aqi.map { "Air quality index \($0), \(AirQualityCategory(aqi: Double($0)).name.lowercased())" } }

    /// VoiceOver's "Water quality 52 MPN, good". Without "good" unless the city says the beach is
    /// safe, and nil during a beach warning, which takes its place.
    var qualitySpoken: String? {
        warning == nil ? quality.map { "Water quality \($0.value.replacingOccurrences(of: "<", with: "under ")) MPN\($0.over ? ", poor" : beach.safe ? ", good" : "")" } : nil
    }
}
