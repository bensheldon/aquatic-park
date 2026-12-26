import UIKit

/// How the watch app's Current page writes its times: "9:34 pm" where every line fits, or else "9:34p" for all of them.
enum WatchTimes {
    /// The smallest text a line gets before the times are shortened, and the least room before a time.
    static let size: CGFloat = 13, gap: CGFloat = 7

    static func short(_ events: [Event], width: CGFloat) -> Bool {
        events.contains { e in
            let name = (WatchMoment.name(e) as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .medium)])
            let time = (Glance.clock(e.t) as NSString).size(withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)])
            return ceil(name.width) + gap + ceil(time.width) > width
        }
    }

    static func text(_ t: Date, short: Bool) -> String { short ? Parsers.clock(t) : Glance.clock(t) }
}
