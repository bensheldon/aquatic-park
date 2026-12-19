import Foundation
import Observation

/// Chart window: this many hours back from now and forward from now.
enum Window {
    static let pastHours = 12
    static let futureHours = 36
    static func range(now: Date) -> ClosedRange<Date> {
        now.addingTimeInterval(-Double(pastHours) * 3600)...now.addingTimeInterval(Double(futureHours) * 3600)
    }
}

@MainActor @Observable
final class DashboardStore {
    var tide: [Point] = []
    var tideHiLo: [Event] = []
    var current: [Point] = []
    var currentEvents: [Event] = []
    var hours: [HourForecast] = []
    var tempF: [Point] = []
    var rainPct: [Point] = []
    var windMph: [Point] = []
    var skyCover: [Point] = []
    /// Hourly US AQI at Aquatic Park, modeled (Open-Meteo). API mode only.
    var airQuality: [Point] = []
    /// Water temperature history (°F) at `waterTempWhere`.
    var waterTempHistory: [Point] = []
    var cityStatus: String?
    var citySample: CitySample?
    /// Recent city samples, newest first, for the water chart.
    var citySamples: [CitySample] = []
    var surfrider: SurfriderSample?
    var waterTempF: Double?
    var waterTempWhere: String?
    var streamID: String = Parsers.fallbackStreamID
    /// Updated at: when the app last refreshed its copy of data from its API.
    var updatedAt: Date?
    /// The last check couldn't reach the API, so the app shows its saved copy.
    var offline: Bool { failed.contains("api") }
    /// Every third-party source, with when our API last fetched it.
    var sources: [ProviderSource] = []
    /// The data is over 2 hours old (the API hasn't updated, or can't be reached).
    var failed: [String] = []
    var isLoading = false

    /// Generic UA: NWS asks every client to send one.
    static let userAgent = "AquaticParkSwim/1.0 (iOS)"

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    private func request(_ url: String) throws -> URLRequest {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var r = URLRequest(url: u)
        r.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/geo+json, application/json", forHTTPHeaderField: "Accept")
        return r
    }

    /// What the tab bar shows after the user taps the selected tab again.
    enum UserRefresh { case idle, loading, offline }
    var userRefresh: UserRefresh = .idle

    /// A refresh that the user asked for, by tapping the selected tab again. "Loading" stays at
    /// least 0.8 seconds, so it's visible even when the server answers at once. If the API can't
    /// be reached, "Offline" shows for 3 seconds instead.
    func refreshForUser() async {
        if userRefresh != .idle { return }
        userRefresh = .loading
        async let minimum: Void? = try? Task.sleep(for: .seconds(0.8))
        await refresh()
        _ = await minimum
        if apiUnreachable {
            userRefresh = .offline
            try? await Task.sleep(for: .seconds(Self.offlineSeconds))
        }
        userRefresh = .idle
    }

    /// How long "Offline" shows. `-offlineSeconds N` on launch changes it, so a UI test on a slow
    /// simulator has time to see it.
    static var offlineSeconds: Double {
        let v = UserDefaults.standard.double(forKey: "offlineSeconds"); return v > 0 ? v : 3
    }

    /// The last refresh couldn't reach the API. The app shows its saved data instead.
    private var apiUnreachable: Bool { failed.contains("api") }

    /// Fetches every feed in parallel. A failing feed keeps its previous data and is listed in `failed`.
    func refresh() async {
        if isLoading { return }
        isLoading = true
        defer { isLoading = false }

        var parsed: ParsedFeeds
        if let url = Self.apiURL { parsed = await fetchAPI(url) } else { parsed = ParsedFeeds(); parsed.failed = ["api"] }

        func set<T: Equatable>(_ kp: ReferenceWritableKeyPath<DashboardStore, T>, _ v: T?) {
            if let v, self[keyPath: kp] != v { self[keyPath: kp] = v }
        }
        set(\.tideHiLo, parsed.tideHiLo); set(\.tide, parsed.tide)
        set(\.current, parsed.current); set(\.currentEvents, parsed.currentEvents)
        set(\.hours, parsed.hours); set(\.tempF, parsed.tempF); set(\.rainPct, parsed.rainPct); set(\.windMph, parsed.windMph); set(\.skyCover, parsed.skyCover); set(\.airQuality, parsed.airQuality)
        set(\.cityStatus, parsed.cityStatus); set(\.citySample, parsed.citySample); set(\.citySamples, parsed.citySamples); set(\.surfrider, parsed.surfrider)
        set(\.streamID, parsed.streamID)
        if let temp = parsed.waterTempF {
            if waterTempF != temp { waterTempF = temp }
            if waterTempWhere != parsed.waterTempWhere { waterTempWhere = parsed.waterTempWhere }
            set(\.waterTempHistory, parsed.waterTempHistory)
        }
        if self.failed != parsed.failed { self.failed = parsed.failed }
        set(\.sources, parsed.sources)
        if updatedAt != parsed.updatedAt { updatedAt = parsed.updatedAt }
    }

    /// The published API: one request, already normalized.
    /// The API, with a last-good copy on disk: a response only counts if it's a 200 that parses.
    /// If GitHub Pages is down (or serves an error page), the app keeps showing the last good data,
    /// and `updatedAt` is when that copy was saved.
    private func fetchAPI(_ url: URL) async -> ParsedFeeds {
        let key = url.absoluteString
        func parse(_ d: Data) async -> ParsedFeeds? { await Task.detached(priority: .utility) { try? ParsedFeeds(api: d) }.value }
        // Always ask the API, so the app gets each hourly update. When nothing has changed, the
        // server answers 304 and the app reuses its saved copy.
        if let r = try? request(key), let resp = await ResponseCache.conditionalGet(r, session: session), let f = await parse(resp.data) {
            ResponseCache.store(key, resp.data, validators: resp.validators)
            var updated = f; updated.updatedAt = Date()
            return updated
        }
        if let d = ResponseCache.lastGood(key), var f = await parse(d) {
            f.failed.append("api")
            f.updatedAt = ResponseCache.savedAt(key)
            return f
        }
        var f = ParsedFeeds(); f.failed = ["api"]; return f
    }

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

/// A third-party source our API fetches, from v1/latest.json's "sources".
struct ProviderSource: Equatable, Sendable, Identifiable {
    var name: String
    var displayName: String
    var usage: String
    /// Fetched at: when our API last refreshed its copy of this source's data. Nil if it never has.
    var fetchedAt: Date?
    var id: String { name }
}

/// Every feed parsed; nil where a feed failed (its old data is kept).
struct ParsedFeeds: Sendable {
    var tideHiLo: [Event]?, tide: [Point]?, current: [Point]?, currentEvents: [Event]?
    var hours: [HourForecast]?, tempF: [Point]?, rainPct: [Point]?, windMph: [Point]?, skyCover: [Point]?, airQuality: [Point]?
    var cityStatus: String?, citySample: CitySample?, citySamples: [CitySample]?, surfrider: SurfriderSample?, streamID: String?
    var waterTempF: Double?, waterTempWhere: String?, waterTempHistory: [Point]?
    var sources: [ProviderSource]?
    /// Set by the app, not the API: see `DashboardStore.updatedAt`.
    var updatedAt: Date?
    var failed: [String] = []

    init() {}
}

extension DashboardStore {
    /// The app reads all its data from the published API (see api/): the Info.plist's
    /// `APIBaseURL`, or `-apiBaseURL <url>` at launch, for example a local Rails app.
    nonisolated static var apiURL: URL? {
        BayCurrentsStore.apiBase.map { $0.appendingPathComponent("v1/latest.json") }
    }
}
