import Foundation

/// Every feed parsed; nil where a feed failed (its old data is kept).
struct ParsedFeeds: Sendable {
    var tideHiLo: [Event]?, tide: [Point]?, current: [Point]?, currentEvents: [Event]?
    var hours: [HourForecast]?, tempF: [Point]?, rainPct: [Point]?, windMph: [Point]?, gustMph: [Point]?, skyCover: [Point]?, airQuality: [Point]?
    var cityStatus: String?, cityStatusDate: String?, citySample: CitySample?, citySamples: [CitySample]?, surfrider: SurfriderSample?, streamID: String?
    var waterTempF: Double?, waterTempWhere: String?, waterTempHistory: [Point]?
    var advisories: [SmallCraftAdvisory]?
    var sources: [ProviderSource]?
    /// Set by the app, not the API: see `DashboardStore.updatedAt`.
    var updatedAt: Date?
    var failed: [String] = []

    init() {}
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


/// What the App Store and the sources' licenses need the app to show, in the list of sources.
enum About {
    /// Open-Meteo's license (CC BY 4.0) asks for credit and both links.
    static let credits: AttributedString = try! AttributedString(markdown: "Air quality by [Open-Meteo.com](https://open-meteo.com/) "
        + "([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), with Copernicus Atmosphere Monitoring Service data.")
    static let privacyURL = URL(string: "https://bensheldon.github.io/aquatic-park/privacy")!
    static let supportURL = URL(string: "https://bensheldon.github.io/aquatic-park/support")!
}

/// The app and its widgets share data through this App Group: the saved API responses and the
/// °F/°C choice.
enum AppGroup {
    static let id = "group.com.bensheldon.aquaticpark"
    static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }
    /// The shared folder, or nil where the App Group isn't set up (unsigned builds).
    static var container: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) }
}

/// The published API.
enum API {
    /// Generic UA: NWS asks every client to send one.
    static let userAgent = "AquaticParkSwim/1.0 (iOS)"

    /// The published API's base URL (Info.plist APIBaseURL, or `-apiBaseURL` at launch, for
    /// example a local Rails app).
    static var base: URL? {
        let s = UserDefaults.standard.string(forKey: "apiBaseURL") ?? (Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String) ?? ""
        return URL(string: s).flatMap { $0.scheme == nil ? nil : $0 }
    }

    static var latestURL: URL? { base.map { $0.appendingPathComponent("v1/latest.json") } }
}

/// Loads `v1/latest.json`, with a last-good copy on disk: a response only counts if it's a 200
/// that parses. If GitHub Pages is down (or serves an error page), it returns the last good data,
/// with "api" in `failed` and `updatedAt` set to when that copy was saved. The app and the widgets
/// both use it, and share the saved copy.
enum LatestFeed {
    static func load(_ url: URL? = API.latestURL, session: URLSession) async -> ParsedFeeds {
        guard let url else { var f = ParsedFeeds(); f.failed = ["api"]; return f }
        let key = url.absoluteString
        func parse(_ d: Data) async -> ParsedFeeds? { await Task.detached(priority: .utility) { try? ParsedFeeds(api: d) }.value }
        var r = URLRequest(url: url)
        r.setValue(API.userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        // Always ask the API, so each hourly update arrives. When nothing has changed, the server
        // answers 304 and the saved copy is reused.
        if let resp = await ResponseCache.conditionalGet(r, session: session), let f = await parse(resp.data) {
            ResponseCache.store(key, resp.data, validators: resp.validators)
            var updated = f; updated.updatedAt = Date()
            return updated
        }
        return saved(url)
    }

    /// The saved copy only, without asking the API.
    static func saved(_ url: URL? = API.latestURL) -> ParsedFeeds {
        if let key = url?.absoluteString, let d = ResponseCache.lastGood(key), var f = try? ParsedFeeds(api: d) {
            f.failed.append("api")
            f.updatedAt = ResponseCache.savedAt(key)
            return f
        }
        var f = ParsedFeeds(); f.failed = ["api"]; return f
    }
}
