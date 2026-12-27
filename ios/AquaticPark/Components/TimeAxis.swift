import SwiftUI

/// Maps times in the chart window to x positions.
struct TimeAxis {
    let t0: Date, t1: Date, left: CGFloat, right: CGFloat
    init(now: Date, left: CGFloat, right: CGFloat) {
        let r = Window.range(now: now)
        t0 = r.lowerBound; t1 = r.upperBound; self.left = left; self.right = right
    }
    init(range r: ClosedRange<Date>, left: CGFloat, right: CGFloat) {
        t0 = r.lowerBound; t1 = r.upperBound; self.left = left; self.right = right
    }
    func x(_ t: Date) -> CGFloat {
        left + (right - left) * CGFloat(t.timeIntervalSince(t0) / t1.timeIntervalSince(t0))
    }
    func contains(_ t: Date) -> Bool { t >= t0 && t <= t1 }

    /// Whole hours in the window whose SF hour-of-day passes `filter`.
    func hours(where filter: (Int) -> Bool) -> [(Date, Int)] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = sfTimeZone
        var start = cal.dateInterval(of: .hour, for: t0)!.start
        var out: [(Date, Int)] = []
        while start <= t1 {
            let hr = cal.component(.hour, from: start)
            if start >= t0 && filter(hr) { out.append((start, hr)) }
            start += 3600
        }
        return out
    }
}

private let weekdayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = sfTimeZone
    f.dateFormat = "EEE"
    return f
}()

func hourTickLabel(_ t: Date, _ hr: Int) -> String {
    if hr == 0 { return weekdayFormatter.string(from: t) }
    if hr == 12 { return "12p" }
    return hr < 12 ? "\(hr)a" : "\(hr - 12)p"
}
