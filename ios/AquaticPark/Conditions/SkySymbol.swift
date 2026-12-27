import Foundation

/// Rough SF Symbol for an NWS shortForecast.
func symbol(for sky: String, at t: Date) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = sfTimeZone
    let hr = cal.component(.hour, from: t)
    let night = hr < 7 || hr >= 18
    let s = sky.lowercased()
    if s.contains("thunder") { return "cloud.bolt.rain.fill" }
    if s.contains("snow") { return "cloud.snow.fill" }
    if s.contains("rain") || s.contains("shower") || s.contains("drizzle") { return "cloud.rain.fill" }
    if s.contains("fog") || s.contains("haze") { return "cloud.fog.fill" }
    if s.contains("partly") || s.contains("mostly sunny") || s.contains("mostly clear") { return night ? "cloud.moon.fill" : "cloud.sun.fill" }
    if s.contains("cloudy") || s.contains("overcast") { return "cloud.fill" }
    if s.contains("wind") || s.contains("breez") { return "wind" }
    return night ? "moon.stars.fill" : "sun.max.fill"
}
