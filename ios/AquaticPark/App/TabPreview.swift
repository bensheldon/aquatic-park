import SwiftUI

/// Short live readouts for the tab bar labels, falling back to the tab name without data.
@MainActor struct TabPreview {
    let store: DashboardStore
    let now: Date
    /// The temperature unit, from the °F/°C toggle or the phone's setting.
    var fahrenheit: Bool = Temperature.fahrenheit
    /// The conditions tab leaves out the wind where the tab bar has no room for it.
    var showsWind = true

    /// "1.3 kt ebb"
    var current: String {
        guard !store.current.isEmpty else { return "Current" }
        let v = Parsers.interp(store.current, at: now)
        if abs(v) < 0.05 { return "Slack" }
        return String(format: "%.1f kt %@", abs(v), v >= 0 ? "flood" : "ebb")
    }

    private var velocity: Double? { store.current.isEmpty ? nil : Parsers.interp(store.current, at: now) }

    /// Ebb green, flood blue, slack/unknown white.
    var currentColor: Color {
        guard let v = velocity, abs(v) >= 0.05 else { return .white }
        return v >= 0 ? Palette.flood : Palette.ebb
    }

    /// Wavy arrow matching the chart: ebb points left, flood right, slack is a wave with no head.
    /// In the current's color, or white on the selected tab.
    func currentIcon(selected: Bool) -> UIImage {
        let v = velocity ?? 0
        // Any current at all shows its direction, even at slack. Only 0.0 kt has no head.
        let dir: Int = velocity == nil || abs(v) < 0.05 ? 0 : (v >= 0 ? 1 : -1)
        // Tilted to show where the current is in its cycle, in 5° steps so a few images cover it.
        let tilt = dir == 0 ? 0 : (CurrentTilt.degrees(at: now, events: store.currentEvents) / 5).rounded() * 5
        // Shaft length for the speed, in tenths, for the same reason.
        let length = (CurrentTilt.length(speed: v, at: now, events: store.currentEvents) * 10).rounded() / 10
        let key = "\(dir) \(Int(tilt)) \(length) \(selected)"
        if let cached = Self.arrowCache[key] { return cached }
        let img = Self.wavyArrow(direction: dir, color: UIColor(selected ? .white : currentColor), tilt: tilt, length: length)
        Self.arrowCache[key] = img
        return img
    }
    private static var arrowCache: [String: UIImage] = [:]

    /// A wavy shaft, the same wave as the Water icon's, with a filled triangle head. `direction`: 1 right, -1 left,
    /// 0 no head. The wave runs up to the head's base, so the head doesn't swallow it. Drawn `.alwaysOriginal` so the tab bar keeps its color.
    /// `tilt`: degrees the head tips up (negative: down), turning about the center.
    /// `wavyArrow`, kept and reused: the Current tab's header asks for one on every scroll frame. The
    /// tilt is rounded to 2° and the length to 0.05, finer than the eye can tell at this size.
    static func cachedArrow(direction: Int, color: Color, size: CGFloat, tilt: Double, length: Double) -> UIImage {
        let t = (tilt / 2).rounded() * 2, l = (length * 20).rounded() / 20
        let key = "\(direction) \(t) \(l) \(size) \(color.description)"
        if let cached = bigArrowCache[key] { return cached }
        let img = wavyArrow(direction: direction, color: UIColor(color), size: size, tilt: t, length: l)
        if bigArrowCache.count > 400 { bigArrowCache.removeAll() }
        bigArrowCache[key] = img
        return img
    }
    private static var bigArrowCache: [String: UIImage] = [:]

    /// `length`: the shaft's share of its full length (see `CurrentTilt.length`).
    static func wavyArrow(direction: Int, color: UIColor, size: CGFloat = 25, tilt: Double = 0, length: Double = 1) -> UIImage {
        WavyArrow.image(direction: direction, color: color, size: size, tilt: tilt, length: length)
    }

    /// The conditions tab's label, always the same two values: the wind, then the water temperature, "4 kt · 59°F".
    /// Without room for the wind, "59°F".
    var glance: String {
        let wind = hour.flatMap { $0.wind.split(separator: " ").last.map { "\($0) kt" } }
        let water = store.waterTempF.map { Temperature.degrees($0, fahrenheit: fahrenheit) }
        if !showsWind, let water { return water }
        let parts = [wind, water].compactMap { $0 }
        return parts.isEmpty ? "Conditions" : parts.joined(separator: " · ")
    }

    /// The Water tab's icon: air quality above the wave, water quality below.
    var airAndWaterIcon: UIImage {
        let aqi = store.airQuality.isEmpty ? nil : AirQualityCategory(aqi: Parsers.interp(store.airQuality, at: now))
        return WaterQuality.airAndWaterIcon(air: aqi, water: quality)
    }

    var quality: WaterQuality {
        WaterQuality(beach: BeachStatus(status: store.cityStatus, date: store.cityStatusDate, at: now, now: now), city: store.citySample, surfrider: store.surfrider)
    }

    var weatherSymbol: String { hour.map { symbol(for: $0.sky, at: $0.t) } ?? "cloud.sun" }

    private var hour: HourForecast? { store.hours.last(where: { $0.t <= now }) ?? store.hours.first }
}
