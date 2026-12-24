import Foundation
import Observation

/// The app's clock. Views use it instead of `Date()` for anything about "now".
/// It's normally the real time. With the `-clockRate N` launch argument it runs N times as fast,
/// so a UI test can let several minutes pass in a few seconds.
enum AppClock {
    private static let launch = Date()
    private static let rate = max(UserDefaults.standard.double(forKey: "clockRate"), 1)

    static func now() -> Date {
        rate == 1 ? Date() : launch.addingTimeInterval(Date().timeIntervalSince(launch) * rate)
    }

    /// How often a view that follows the clock checks it again: once per minute of app time.
    static var tick: TimeInterval { 60 / rate }
}

/// The time the user has scrolled the charts to. All tabs share it, so switching tabs keeps it.
/// The rules are in ios/BEHAVIOR.md under "Time and Back to now".
@MainActor @Observable
final class Scrub {
    /// A time more than 2 minutes from now counts as time travel. The marker turns amber, and
    /// the Back to now bar takes the place of the tab bar.
    static let travelThreshold: TimeInterval = 120

    nonisolated static func isTraveling(_ time: Date, now: Date) -> Bool {
        abs(time.timeIntervalSince(now)) > travelThreshold
    }

    /// Still ahead, so temperatures say "Forecast". The app counts as at now within 2 minutes.
    nonisolated static func isAhead(_ time: Date, now: Date) -> Bool {
        time > now && isTraveling(time, now: now)
    }

    private let clock: () -> Date

    /// The last time the user selected.
    private(set) var time: Date

    /// True when the user left the charts at now rather than at another time. A tab that
    /// appears then shows the current time, even if minutes have passed since `time` was set.
    private(set) var followsNow: Bool

    /// Where a double tap jumped from, so that the next double tap can go back.
    var returnTo: Date?

    /// Goes up by one each time the user taps the tab that's already selected.
    var reselect = 0

    /// The tab that the user tapped again, so that only that tab reacts.
    var reselectedTab: Tab?

    /// The `-scrubHours N` launch argument starts the app N hours from now, for screenshots.
    init(clock: @escaping () -> Date = AppClock.now,
         startHours: Double = UserDefaults.standard.double(forKey: "scrubHours")) {
        self.clock = clock
        time = clock().addingTimeInterval(startHours * 3600)
        followsNow = startHours == 0
    }

    /// The time that a tab should show when it appears.
    var timeToShow: Date { followsNow ? clock() : time }

    /// Records the time that the user scrolled to.
    func select(_ newTime: Date) {
        time = newTime
        let atNow = !Self.isTraveling(newTime, now: clock())
        // Only write when it changes, so that views reading it don't redraw on every frame.
        if atNow != followsNow { followsNow = atNow }
    }
}

extension Temperature {
    /// "Forecast 54°F" for a time still ahead, or just "54°F" for now and earlier.
    static func text(_ f: Double, digits: Int = 0, fahrenheit: Bool, ahead: Bool) -> String {
        (ahead ? "Forecast " : "") + degrees(f, digits: digits, fahrenheit: fahrenheit)
    }

    /// The temperature at a time, or nil where the data doesn't cover it. `grace`: how long the
    /// last value still counts after the data ends.
    static func at(_ time: Date, in points: [Point], grace: TimeInterval = 0) -> Double? {
        guard let first = points.first, let last = points.last, time >= first.t, time <= last.t + grace else { return nil }
        return Parsers.interp(points, at: time)
    }
}
