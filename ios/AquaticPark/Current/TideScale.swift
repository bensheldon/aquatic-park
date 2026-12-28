import SwiftUI

/// The tide charts' scale. There's room under the lowest tide for its label, so the curve never runs through
/// one: a high's is above the curve and a low's is under it.
///
/// It's the same on every day, so the curve and the line at 0 ft don't move when scrolling loads another day.
struct TideScale {
    static let top: CGFloat = 18, axis: CGFloat = 20, labelRoom: CGFloat = 17
    /// In feet. NOAA's predictions for Pier 41 from 2026 to 2045 go from -1.9 to 7.5.
    static let usual = -2.0...7.5
    private let lo: Double, span: Double, low: CGFloat

    init(curve: [Point], height: CGFloat) {
        let v = curve.map(\.v)
        lo = min(v.min() ?? 0, Self.usual.lowerBound)
        span = max(v.max() ?? 0, Self.usual.upperBound) - lo
        low = height - Self.axis - Self.labelRoom
    }

    func y(_ v: Double) -> CGFloat { low - (low - Self.top) * CGFloat((v - lo) / span) }
    /// The middle of the label of a high or low.
    func labelY(_ v: Double, high: Bool) -> CGFloat { y(v) + (high ? -10 : 10) }
}
