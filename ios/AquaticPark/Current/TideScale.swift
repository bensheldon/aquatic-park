import SwiftUI

/// The tide charts' scale. There's room under the lowest tide for its label, so the curve never runs through
/// one: a high's is above the curve and a low's is under it.
struct TideScale {
    static let top: CGFloat = 18, axis: CGFloat = 20, labelRoom: CGFloat = 17
    private let lo: Double, span: Double, low: CGFloat

    init(curve: [Point], height: CGFloat) {
        let v = curve.map(\.v)
        lo = v.min() ?? 0
        span = max((v.max() ?? 0) - lo, 0.5)
        low = height - Self.axis - Self.labelRoom
    }

    func y(_ v: Double) -> CGFloat { low - (low - Self.top) * CGFloat((v - lo) / span) }
    /// The middle of the label of a high or low.
    func labelY(_ v: Double, high: Bool) -> CGFloat { y(v) + (high ? -10 : 10) }
}
