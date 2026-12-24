import Foundation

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

/// When the app checks the API again. A check that couldn't reach the API ("api" in `failed`) is
/// retried soon, so the "No data" note doesn't stay up for an hour.
enum Refresh {
    /// Whether to check when the app becomes active.
    static func onActive(now: Date, updatedAt: Date?, offline: Bool) -> Bool {
        guard let updatedAt else { return true }
        return offline || now.timeIntervalSince(updatedAt) > 3600
    }

    /// Seconds until the next check while the app is open.
    static func next(offline: Bool) -> TimeInterval { offline ? 60 : 3600 }
}

/// The footer's text. Updated at is when the app last refreshed its copy of data from its API.
enum FooterText {
    static func text(updatedAt: Date, offline: Bool, now: Date) -> String {
        let at = when(updatedAt, now: now)
        return offline ? "Offline · updated \(at)" : "Updated \(at)"
    }

    /// "9:55 AM" today, "Yesterday 9:55 AM", or "Mon 9:55 AM" further back, in San Francisco time.
    static func when(_ t: Date, now: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: t), to: cal.startOfDay(for: now)).day ?? 0
        let time = timeFormatter.string(from: t)
        switch days {
        case ...0: return time
        case 1: return "yesterday \(time)"
        default: return "\(dayFormatter.string(from: t)) \(time)"
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.timeZone = sfTimeZone; f.dateFormat = "h:mm a"; return f
    }()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.timeZone = sfTimeZone; f.dateFormat = "EEE"; return f
    }()
}
