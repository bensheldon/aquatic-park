import Foundation
import Observation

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
