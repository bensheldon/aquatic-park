import Foundation

/// Solar elevation for Aquatic Park, from the NOAA low-precision formulas (good to ~0.5°,
/// which puts sunrise/sunset within a couple of minutes).
enum Sun {
    static let latitude = 37.8065, longitude = -122.4233

    /// Degrees above the horizon (negative below).
    static func altitude(at date: Date, lat: Double = latitude, lon: Double = longitude) -> Double {
        let rad = Double.pi / 180
        let n = date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545.0
        let L = (280.460 + 0.9856474 * n).truncatingRemainder(dividingBy: 360)
        let g = (357.528 + 0.9856003 * n) * rad
        let lambda = (L + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let eps = (23.439 - 0.0000004 * n) * rad
        let ra = atan2(cos(eps) * sin(lambda), cos(lambda)) / rad
        let dec = asin(sin(eps) * sin(lambda))
        let gmst = (280.46061837 + 360.98564736629 * n).truncatingRemainder(dividingBy: 360)
        let ha = (gmst + lon - ra) * rad
        let alt = asin(sin(lat * rad) * sin(dec) + cos(lat * rad) * cos(dec) * cos(ha))
        return alt / rad
    }
}
