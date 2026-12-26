import SwiftUI

/// Colors from the Android InfoBar / CurrentSidebar.
enum Palette {
    static func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: a)
    }
    /// Text comes in two colors only: primary for values and titles, secondary for labels,
    /// axis ticks and anything that's waiting or out of date.
    static let primary = rgb(0xF0, 0xF0, 0xF0)
    static let secondary = rgb(0x9A, 0x9A, 0x9A)
    static let secondaryUIColor = UIColor(red: 0x9A / 255.0, green: 0x9A / 255.0, blue: 0x9A / 255.0, alpha: 1)
    static let tide = rgb(0x3A, 0x6F, 0xF0)
    /// The one color for controls: switches, buttons, menus and selected weekdays. The selected tab is
    /// white instead, whatever the current is doing: green and the flood blue are only for data.
    static let control = tide
    static let tideLabel = rgb(0x9C, 0xB8, 0xFF)
    static let ebb = rgb(0x5C, 0xD6, 0x9A)
    static let flood = rgb(0x5A, 0xB8, 0xFF)
    static let temp = rgb(0xFF, 0x7A, 0x6B)
    static let tempLabel = rgb(0xFF, 0x9A, 0x8C)
    static let rain = rgb(0x5A, 0xB8, 0xFF, 150.0 / 255)
    static let wind = rgb(0x86, 0xA8, 0xFF)
    /// The scrub marker while time traveling (white means "now").
    static let travel = rgb(0xFF, 0xC8, 0x3C)
    static let waterTemp = rgb(0x3D, 0x6B, 0xFF)
    static let rainLabel = rgb(0x8C, 0xC8, 0xFF)
    static let green = rgb(0x46, 0xA7, 0x58)
    static let amber = rgb(0xF5, 0xA6, 0x23)
    static let red = rgb(0xE5, 0x48, 0x4D)
    static let divider = Color.white.opacity(60.0 / 255)
    static let grid = Color.white.opacity(28.0 / 255)
    static let card = Color.white.opacity(0.06)

    /// The EPA's color for each AQI category, softened for a dark background.
    static func aqi(_ c: AirQualityCategory) -> Color {
        switch c {
        case .good: green
        case .moderate: rgb(0xF2, 0xD3, 0x3B)
        case .sensitive: amber
        case .unhealthy: red
        case .veryUnhealthy: rgb(0xB0, 0x6B, 0xD9)
        case .hazardous: rgb(0xA0, 0x3A, 0x4E)
        }
    }
}

/// The app's temperature unit. The data is in °F. It's °F when the phone's measurement system is
/// US and °C otherwise, unless the °F/°C toggle under the Live tab's summary saved the other one.
/// Views that show a temperature read `@AppStorage(Temperature.key)` so they redraw when it changes.
enum Temperature {
    static let key = "temperatureUnit"
    static let systemFahrenheit = Locale.current.measurementSystem == .us

    /// The saved choice: "F", "C", or empty to follow the phone.
    static func fahrenheit(saved: String) -> Bool { saved.isEmpty ? systemFahrenheit : saved == "F" }
    static var fahrenheit: Bool { fahrenheit(saved: UserDefaults.standard.string(forKey: key) ?? "") }

    /// A °F value in the app's unit.
    static func value(_ f: Double, fahrenheit: Bool = Temperature.fahrenheit) -> Double { fahrenheit ? f : (f - 32) * 5 / 9 }

    /// "54°F" or "12°C", in the app's unit. The unit always shows.
    static func degrees(_ f: Double, digits: Int = 0, fahrenheit: Bool = Temperature.fahrenheit) -> String {
        String(format: "%.\(digits)f", value(f, fahrenheit: fahrenheit)) + (fahrenheit ? "°F" : "°C")
    }
}
