import Foundation
import Observation
import WidgetKit

/// The watch app's data: the saved copy at once, then the API's.
@MainActor @Observable
final class WatchStore {
    private(set) var feeds = LatestFeed.saved()
    /// The last check couldn't reach the API. False until there's been one.
    private(set) var offline = false
    private var checked = false
    private var loading = false

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    /// When it last asked, so that offline it asks once a minute, not every time the clock ticks.
    private var askedAt = Date.distantPast

    func refreshIfNeeded(now: Date) async {
        guard !loading, !checked || (Refresh.onActive(now: now, updatedAt: feeds.updatedAt, offline: offline)
                                     && now.timeIntervalSince(askedAt) >= Refresh.next(offline: true)) else { return }
        loading = true
        askedAt = now
        defer { loading = false }
        let new = await LatestFeed.load(session: session)
        checked = true
        offline = new.failed.contains("api")
        if new.current != nil || feeds.current == nil { feeds = new }
        if !offline { WidgetCenter.shared.reloadAllTimelines() }
    }
}
