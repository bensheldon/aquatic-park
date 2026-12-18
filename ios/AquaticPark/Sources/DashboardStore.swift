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

    private static let noaa = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter"
    private static let nwsHourly = "https://api.weather.gov/gridpoints/MTR/85,107/forecast/hourly"
    private static let nwsGrid = "https://api.weather.gov/gridpoints/MTR/85,107"
    private static let nwsObs = "https://api.weather.gov/stations/SFOC1/observations?limit=100"
    private static let bwtf = "https://bwtf-sf.vercel.app/api/today/"
    private static let dataSF = "https://data.sf.gov/resource/v3fv-x3ux.json?source=BAY%23211_SL&analyte=ENTERO&$order=sample_date%20DESC&$limit=1"
    private static let streamLookup = "https://serc-live-webcam.ps-07f.workers.dev/embed"
    /// Direct mode only. The API uses NOAA's model at Pier 41 instead (see api/).
    private static let waterTempStations = [("9414290", "Golden Gate")]

    /// Generic UA: NWS asks every client to send one.
    static let userAgent = "AquaticParkSwim/1.0 (iOS)"

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// Every direct feed goes through the on-disk cache: a copy saved in the last 15 minutes is
    /// reused, and otherwise the app sends a conditional request. The app fetches hourly anyway,
    /// and this keeps relaunches from requesting everything again.
    private func get(_ url: String) async throws -> Data {
        try await ResponseCache.data(request(url), maxAge: 15 * 60, session: session)
    }

    private func request(_ url: String) throws -> URLRequest {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var r = URLRequest(url: u)
        r.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/geo+json, application/json", forHTTPHeaderField: "Accept")
        return r
    }

    private func noaaGet(_ query: String) async throws -> Data {
        let q = query.replacingOccurrences(of: " ", with: "%20")
        return try await get("\(Self.noaa)?\(q)&units=english&time_zone=lst_ldt&format=json&application=aquatic_park_ios")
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
        switch DataSource.current {
        case .direct: parsed = await fetchDirect(now: Date())
        case .api(let url): parsed = await fetchAPI(url)
        }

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

    /// Every third-party feed, fetched in parallel by the app itself. Handy while prototyping a
    /// new feed before it's added to the API (api/build.rb).
    private func fetchDirect(now: Date) async -> ParsedFeeds {
        // Highs/lows with 12h of margin each side so the cosine curve covers the whole window.
        let tideWin = "&begin_date=\(Parsers.noaaBeginDate(hoursBack: 36, now: now))&range=120"
        // Currents load a wider span (24 h back, 60 h ahead) so the detail view can scrub past the chart window.
        let curWin = "&begin_date=\(Parsers.noaaBeginDate(hoursBack: 24, now: now))&range=86"
        let cb = "station=SFB1204&bin=18&product=currents_predictions\(curWin)"

        async let hiloD = try? noaaGet("station=9414305&product=predictions&datum=MLLW&interval=hilo\(tideWin)")
        async let curD = try? noaaGet(cb + "&interval=30")
        async let ceD = try? noaaGet(cb + "&interval=max_slack")
        async let hourlyD = try? get(Self.nwsHourly)
        async let gridD = try? get(Self.nwsGrid)
        async let obsD = try? get(Self.nwsObs)
        async let replayD = try? get(Self.bwtf + "replay")
        async let srD = try? get(Self.bwtf + "surfrider")
        async let sfD = try? get(Self.dataSF)
        async let streamD = try? get(Self.streamLookup)
        async let wt = waterTemperature(now: now)

        // Parse off the main thread so a refresh never stalls scrolling.
        let raw = RawFeeds(hilo: await hiloD, cur: await curD, ce: await ceD, hourly: await hourlyD, grid: await gridD,
                           obs: await obsD, replay: await replayD, sr: await srD, sf: await sfD, stream: await streamD)
        var parsed = await Task.detached(priority: .utility) { ParsedFeeds(raw) }.value
        let (temp, where_, history) = await wt
        parsed.waterTempF = temp; parsed.waterTempWhere = where_; parsed.waterTempHistory = history
        return parsed
    }

    /// First station with a reading in the last 3 h, plus its last 48 h of readings.
    private func waterTemperature(now: Date) async -> (Double?, String?, [Point]) {
        for (id, name) in Self.waterTempStations {
            let q = "station=\(id)&product=water_temperature&begin_date=\(Parsers.noaaBeginDate(hoursBack: 48, now: now))&range=50"
            guard let d = try? await noaaGet(q) else { continue }
            let series = await Task.detached(priority: .utility) { (try? Parsers.waterTempSeries(d)) ?? [] }.value
            if let last = series.last, now.timeIntervalSince(last.t) < 3 * 3600 {
                return (last.v, name, series)
            }
        }
        return (nil, nil, [])
    }
}

/// Downloaded feed bodies, handed to a background task for parsing.
struct RawFeeds: Sendable {
    var hilo, cur, ce, hourly, grid, obs, replay, sr, sf, stream: Data?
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

    init(_ r: RawFeeds) {
        func mark(_ s: String) { if !failed.contains(s) { failed.append(s) } }
        if let d = r.hilo, let hl = try? Parsers.tideHiLo(d), !hl.isEmpty {
            tideHiLo = hl
            tide = Parsers.curveFromHiLo(hl)
        } else { mark("tides") }
        if let d = r.cur, let c = try? Parsers.currentCurve(d) { current = c } else { mark("currents") }
        if let d = r.ce, let e = try? Parsers.currentEvents(d) { currentEvents = e } else { mark("currents") }
        if let d = r.hourly, let h = try? Parsers.hourly(d) { hours = h } else { mark("weather") }
        if let d = r.grid, let g = try? Parsers.grid(d) {
            var temps = g.temps
            if let od = r.obs, let obs = try? Parsers.observations(od) {
                temps = Parsers.mergeTemps(observed: obs, forecast: temps)
            }
            tempF = temps; rainPct = g.rain; windMph = g.windMph
            skyCover = Parsers.skyCover(d)
        } else { mark("weather") }
        if let d = r.replay, let s = try? Parsers.replayStatus(d) { cityStatus = s } else { mark("water") }
        if let d = r.sf, let s = try? Parsers.dataSF(d) { citySample = s } else { mark("water") }
        if let d = r.sr, let s = try? Parsers.surfrider(d) { surfrider = s } else { mark("water") }
        if let d = r.stream, let html = String(data: d, encoding: .utf8) { streamID = Parsers.streamID(fromHTML: html) }
    }
}

/// Where the app gets its data. Debug builds hit the feeds directly (so new data can be
/// prototyped without deploying the API); Release builds use the API once `APIBaseURL` is set
/// in Info.plist. Override at launch with `-dataSource direct|api` and `-apiBaseURL <url>`.
enum DataSource {
    case direct
    case api(URL)

    static var current: DataSource {
        let d = UserDefaults.standard
        let base = d.string(forKey: "apiBaseURL") ?? (Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String) ?? ""
        let api = URL(string: base).map { $0.appendingPathComponent("v1/latest.json") }
        switch d.string(forKey: "dataSource") {
        case "direct": return .direct
        case "api": return api.map { .api($0) } ?? .direct
        default:
            #if DEBUG
            return .direct
            #else
            return api.map { .api($0) } ?? .direct
            #endif
        }
    }
}
