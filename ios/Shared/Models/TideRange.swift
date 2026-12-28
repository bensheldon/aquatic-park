/// The heights the tide charts show, in feet.
enum TideRange {
    /// NOAA's predictions for Pier 41 from 2026 to 2045 go from -1.9 to 7.5. Showing them all keeps the curve
    /// and the line at 0 ft in the same place on every day.
    static let usual = -2.0...7.5

    /// The usual heights, or more if one of `tides` is outside them.
    static func showing(_ tides: [Double]) -> ClosedRange<Double> {
        min(tides.min() ?? 0, usual.lowerBound)...max(tides.max() ?? 0, usual.upperBound)
    }
}
