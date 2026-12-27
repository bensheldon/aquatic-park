import Foundation

/// One prediction station's max/slack events and its mean flood/ebb directions.
struct BayPrediction: Equatable {
    var events: [Event]
    var floodDir: Double
    var ebbDir: Double

    /// Cosine interpolation between max flood, slack and max ebb (like the tide curve).
    func current(at t: Date) -> BayCurrent? {
        guard let i = events.firstIndex(where: { $0.t > t }), i > 0 else { return nil }
        let a = events[i - 1], b = events[i]
        let f = t.timeIntervalSince(a.t) / b.t.timeIntervalSince(a.t)
        let v = a.v + (b.v - a.v) * (1 - cos(.pi * f)) / 2
        return BayCurrent(knots: abs(v), toward: v >= 0 ? floodDir : ebbDir, flood: v >= 0)
    }
}
