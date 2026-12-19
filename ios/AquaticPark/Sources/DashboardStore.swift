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
    var fetchedAt: Date?
    /// When the data itself was fetched from the sources (the API's fetchedAt); nil in direct mode.
    var dataFetchedAt: Date?
    /// The data is over 2 hours old (the API hasn't updated, or can't be reached).
    var isStale: Bool { dataFetchedAt.map { Date().timeIntervalSince($0) > 2 * 3600 } ?? false }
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
        if dataFetchedAt != parsed.sourceFetchedAt { dataFetchedAt = parsed.sourceFetchedAt }
        fetchedAt = Date()
    }

    /// The published API: one request, already normalized.
    /// The API, with a last-good copy on disk: a response only counts if it's a 200 that parses.
    /// If GitHub Pages is down (or serves an error page), the app keeps showing the last good data,
    /// which `dataFetchedAt` marks as old.
    private func fetchAPI(_ url: URL) async -> ParsedFeeds {
        let key = url.absoluteString
        func parse(_ d: Data) async -> ParsedFeeds? { await Task.detached(priority: .utility) { try? ParsedFeeds(api: d) }.value }
        // Always ask the API, so the app gets each hourly update. When nothing has changed, the
        // server answers 304 and the app reuses its saved copy.
        if let r = try? request(key), let resp = await ResponseCache.conditionalGet(r, session: session), let f = await parse(resp.data) {
            ResponseCache.store(key, resp.data, validators: resp.validators)
            return f
        }
        if let d = ResponseCache.lastGood(key), var f = await parse(d) {
            f.failed.append("api")
            return f
        }
        var f = ParsedFeeds(); f.failed = ["api"]; return f
    }

}

/// Every feed parsed; nil where a feed failed (its old data is kept).
struct ParsedFeeds: Sendable {
    var tideHiLo: [Event]?, tide: [Point]?, current: [Point]?, currentEvents: [Event]?
    var hours: [HourForecast]?, tempF: [Point]?, rainPct: [Point]?, windMph: [Point]?, skyCover: [Point]?, airQuality: [Point]?
    var cityStatus: String?, citySample: CitySample?, citySamples: [CitySample]?, surfrider: SurfriderSample?, streamID: String?
    var waterTempF: Double?, waterTempWhere: String?, waterTempHistory: [Point]?
    var sourceFetchedAt: Date?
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
