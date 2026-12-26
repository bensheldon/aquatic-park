import Foundation

/// The icon on the iPhone's Back to now bar and the watch app's time.
enum BackToNow {
    /// Points to where now is on the charts: left when the time shown is later than now, right when it's
    /// earlier. The two symbols mirror each other, so they're the same size.
    static func symbol(showing time: Date, now: Date) -> String {
        time < now ? "arrow.uturn.right" : "arrow.uturn.left"
    }
}
