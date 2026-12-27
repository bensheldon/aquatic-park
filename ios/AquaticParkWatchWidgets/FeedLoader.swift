import Foundation

/// One request for all the complications: they ask for their timelines at about the same time.
actor FeedLoader {
    static let shared = FeedLoader()
    private var loading: Task<ParsedFeeds, Never>?

    func load() async -> ParsedFeeds {
        // The watch app or another complication just got it.
        if let key = API.latestURL?.absoluteString, let at = ResponseCache.savedAt(key), Date.now.timeIntervalSince(at) < 300 {
            let saved = LatestFeed.saved()
            if saved.current != nil { return saved }
        }
        if let loading { return await loading.value }
        let task = Task { await LatestFeed.load(session: .shared) }
        loading = task
        defer { loading = nil }
        return await task.value
    }
}
