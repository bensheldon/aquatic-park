import WidgetKit

struct ConditionsEntry: TimelineEntry {
    var date: Date
    var glance: Glance
    var fahrenheit: Bool
    /// The tide from 6 hours before `date` to 18 hours after, for the strip along the bottom.
    var tide: [Point] = []

    static let tideBefore: TimeInterval = 6 * 3600, tideAfter: TimeInterval = 18 * 3600
    static func tide(_ all: [Point]?, at t: Date) -> [Point] {
        (all ?? []).filter { $0.t >= t - tideBefore - 600 && $0.t <= t + tideAfter + 600 }
    }
}
