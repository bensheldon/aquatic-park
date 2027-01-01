import Foundation
import Observation
import WidgetKit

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
    var gustMph: [Point] = []
    var skyCover: [Point] = []
    /// Hourly US AQI at Aquatic Park, modeled (Open-Meteo). API mode only.
    var airQuality: [Point] = []
    /// Water temperature history (°F) at `waterTempWhere`.
    var waterTempHistory: [Point] = []
    var cityStatus: String?
    /// The day `cityStatus` is for, yyyy-MM-dd.
    var cityStatusDate: String?
    var citySample: CitySample?
    /// Recent city samples, newest first, for the water chart.
    var citySamples: [CitySample] = []
    var surfrider: SurfriderSample?
    var advisories: [SmallCraftAdvisory] = []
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
    /// Day files loaded as the charts scroll ahead of v1/latest.json (see `DayFeed`).
    private var aheadDays: [String: ParsedFeeds] = [:]
    private var loadingAhead: String?

    private let session: URLSession

    /// Tests pass a session with a stub server.
    init(session: URLSession? = nil) {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = session ?? URLSession(configuration: c)
    }

    /// What the tab bar shows after the user taps the selected tab again.
    enum UserRefresh { case idle, loading, offline }
    var userRefresh: UserRefresh = .idle

    /// A refresh that the user asked for, by tapping the selected tab again. "Loading" stays at
    /// least 0.8 seconds, so it's visible even when the server answers at once. If the API can't
    /// be reached, "Offline" shows for 3 seconds instead. No UI test can see the turning arrow: XCUITest
    /// waits for animations to finish before it returns from a tap.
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
        // Fresh data, so the days loaded ahead are fetched again too (each is a 304 if unchanged). This
        // comes before any of it is set, so that the charts never lose the day they show.
        if !aheadDays.isEmpty, !parsed.failed.contains("api") {
            let fresh = await DayFeed.load(aheadDays.keys.sorted(), session: session)
            aheadDays.merge(fresh) { $1 }
        }

        func set<T: Equatable>(_ kp: ReferenceWritableKeyPath<DashboardStore, T>, _ v: T?) {
            if let v, self[keyPath: kp] != v { self[keyPath: kp] = v }
        }
        set(\.tideHiLo, parsed.tideHiLo); set(\.tide, parsed.tide)
        set(\.current, parsed.current); set(\.currentEvents, parsed.currentEvents)
        set(\.hours, parsed.hours); set(\.tempF, parsed.tempF); set(\.rainPct, parsed.rainPct); set(\.windMph, parsed.windMph); set(\.gustMph, parsed.gustMph); set(\.skyCover, parsed.skyCover); set(\.airQuality, parsed.airQuality)
        set(\.cityStatus, parsed.cityStatus); set(\.cityStatusDate, parsed.cityStatusDate); set(\.citySample, parsed.citySample); set(\.citySamples, parsed.citySamples); set(\.surfrider, parsed.surfrider)
        set(\.streamID, parsed.streamID); set(\.advisories, parsed.advisories)
        if let temp = parsed.waterTempF {
            if waterTempF != temp { waterTempF = temp }
            if waterTempWhere != parsed.waterTempWhere { waterTempWhere = parsed.waterTempWhere }
            set(\.waterTempHistory, parsed.waterTempHistory)
        }
        if self.failed != parsed.failed { self.failed = parsed.failed }
        set(\.sources, parsed.sources)
        if updatedAt != parsed.updatedAt { updatedAt = parsed.updatedAt }
        if !aheadDays.isEmpty { apply(DayFeed.extend(feeds, with: aheadDays)) }
        // The widgets read the copy the app just saved. Reloads asked for while the app is open
        // don't count against the widgets' daily budget.
        if !apiUnreachable { WidgetCenter.shared.reloadAllTimelines() }
        // The swims' Live Activities carry the predicted conditions, so they get the new data too.
        await ScheduleActivities.sync(feeds: feeds)
    }

    /// Loads the next day once the charts scroll within 12 hours of where the data ends, so they
    /// can keep scrolling ahead, a day at a time, up to the days the API publishes.
    func loadAhead(scrolledTo t: Date, now: Date = AppClock.now()) {
        guard let day = DayFeed.nextDay(scrolledTo: t, dataEnd: current.last?.t, now: now),
              loadingAhead == nil, aheadDays[day] == nil else { return }
        loadingAhead = day
        Task {
            defer { loadingAhead = nil }
            add(await DayFeed.load([day], session: session))
        }
    }

    /// Loads every day between the end of the data and `t`, for a jump to `t`. False if any of them can't
    /// be loaded, and then nothing changes, so the charts never have a gap.
    func load(through t: Date) async -> Bool {
        guard let end = current.last?.t else { return false }
        let days = DayFeed.days(from: end, through: t)
        let loaded = await DayFeed.load(days, session: session)
        guard !Task.isCancelled, days.allSatisfy({ loaded[$0]?.current?.isEmpty == false }) else { return false }
        add(loaded)
        return current.last.map { $0.t >= t } ?? false
    }

    private func add(_ days: [String: ParsedFeeds]) {
        let usable = days.filter { $0.value.current?.isEmpty == false }
        guard !usable.isEmpty else { return }
        aheadDays.merge(usable) { $1 }
        apply(DayFeed.extend(feeds, with: aheadDays))
    }

    /// Sets the series that day files extend.
    private func apply(_ f: ParsedFeeds) {
        if let v = f.current, v != current { current = v }
        if let v = f.currentEvents, v != currentEvents { currentEvents = v }
        if let v = f.tideHiLo, v != tideHiLo { tideHiLo = v }
        if let v = f.tide, v != tide { tide = v }
        if let v = f.hours, v != hours { hours = v }
        if let v = f.tempF, v != tempF { tempF = v }
        if let v = f.rainPct, v != rainPct { rainPct = v }
        if let v = f.windMph, v != windMph { windMph = v }
        if let v = f.gustMph, v != gustMph { gustMph = v }
        if let v = f.skyCover, v != skyCover { skyCover = v }
        if let v = f.airQuality, v != airQuality { airQuality = v }
        if let v = f.waterTempHistory, v != waterTempHistory { waterTempHistory = v }
    }

    /// The data the app holds, in the form `Glance` reads (for the Swims tab and its Live Activities).
    var feeds: ParsedFeeds {
        var f = ParsedFeeds()
        f.tide = tide; f.tideHiLo = tideHiLo; f.current = current; f.currentEvents = currentEvents
        f.hours = hours; f.tempF = tempF; f.rainPct = rainPct; f.windMph = windMph; f.gustMph = gustMph; f.skyCover = skyCover; f.airQuality = airQuality
        f.cityStatus = cityStatus; f.cityStatusDate = cityStatusDate
        f.citySample = citySample; f.citySamples = citySamples; f.surfrider = surfrider; f.waterTempF = waterTempF; f.waterTempHistory = waterTempHistory
        f.advisories = advisories
        return f
    }

    private func fetchAPI(_ url: URL) async -> ParsedFeeds {
        await LatestFeed.load(url, session: session)
    }

}

extension DashboardStore {
    /// The app reads all its data from the published API (see api/): the Info.plist's
    /// `APIBaseURL`, or `-apiBaseURL <url>` at launch, for example a local Rails app.
    nonisolated static var apiURL: URL? {
        API.latestURL
    }
}
