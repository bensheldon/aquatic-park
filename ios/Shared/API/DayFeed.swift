import Foundation

/// The API's v1/days/YYYY-MM-DD.json: the forecasts for one day in San Francisco. v1/latest.json
/// reaches about 3 days ahead; the app fetches a day file only for a swim further out, so it
/// downloads only what it needs.
enum DayFeed {
    /// "2026-12-24": the swim's day in San Francisco.
    static func date(of t: Date) -> String { formatter.string(from: t) }
    private static let formatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "yyyy-MM-dd"; return f
    }()

    static func url(_ date: String) -> URL? { API.base.map { $0.appendingPathComponent("v1/days/\(date).json") } }

    /// The days to fetch: those of swims that start after `latest`'s current ends.
    static func needed(for starts: [Date], latest: ParsedFeeds) -> [String] {
        let end = latest.current?.last?.t ?? .distantPast
        return Array(Set(starts.filter { $0 > end }.map(date(of:)))).sorted()
    }

    /// The data for a swim at `t`: `latest` where its current reaches, otherwise the swim's day
    /// file, with the city's beach status, the water quality samples and the advisories from `latest` (they aren't in day files).
    static func feeds(at t: Date, latest: ParsedFeeds, days: [String: ParsedFeeds]) -> ParsedFeeds {
        if let end = latest.current?.last?.t, t <= end { return latest }
        guard var day = days[date(of: t)] else { return latest }
        day.cityStatus = latest.cityStatus; day.cityStatusDate = latest.cityStatusDate
        day.citySample = latest.citySample; day.citySamples = latest.citySamples; day.surfrider = latest.surfrider
        day.advisories = latest.advisories
        return day
    }

    /// The days the API publishes: today in San Francisco and the next 89.
    static let publishedDays = 90

    /// `base` with the days' data added after it ends, series by series, so the charts can scroll
    /// further ahead. Days are added in date order; a point is added only after the last one.
    static func extend(_ base: ParsedFeeds, with days: [String: ParsedFeeds]) -> ParsedFeeds {
        var f = base
        func add(_ kp: WritableKeyPath<ParsedFeeds, [Point]?>) {
            for d in days.keys.sorted() {
                guard let more = days[d]?[keyPath: kp], !more.isEmpty else { continue }
                let end = f[keyPath: kp]?.last?.t ?? .distantPast
                f[keyPath: kp] = (f[keyPath: kp] ?? []) + more.filter { $0.t > end }
            }
        }
        func add(_ kp: WritableKeyPath<ParsedFeeds, [Event]?>) {
            for d in days.keys.sorted() {
                guard let more = days[d]?[keyPath: kp], !more.isEmpty else { continue }
                let end = f[keyPath: kp]?.last?.t ?? .distantPast
                f[keyPath: kp] = (f[keyPath: kp] ?? []) + more.filter { $0.t > end }
            }
        }
        add(\.current); add(\.currentEvents); add(\.tideHiLo)
        add(\.tempF); add(\.rainPct); add(\.windMph); add(\.gustMph); add(\.skyCover); add(\.airQuality); add(\.waterTempHistory)
        for d in days.keys.sorted() {
            guard let more = days[d]?.hours, !more.isEmpty else { continue }
            let end = f.hours?.last?.t ?? .distantPast
            f.hours = (f.hours ?? []) + more.filter { $0.t > end }
        }
        if let hl = f.tideHiLo, hl != base.tideHiLo { f.tide = Parsers.curveFromHiLo(hl) }
        return f
    }

    /// The next day to fetch so the charts can scroll past `t`: the day after the data ends, once
    /// `t` is within 12 hours of the end, and only while the API publishes it. Nil otherwise.
    static func nextDay(scrolledTo t: Date, dataEnd: Date?, now: Date) -> String? {
        guard let end = dataEnd, t >= end - 12 * 3600 else { return nil }
        let cal = Schedule.calendar
        guard let last = cal.date(byAdding: .day, value: publishedDays - 1, to: cal.startOfDay(for: now)) else { return nil }
        // The day that holds the hour after the data ends.
        let next = end + 3600
        return next < last + 86400 ? date(of: next) : nil
    }

    /// The days to fetch so the data reaches from `end`, where it ends now, to `t`.
    static func days(from end: Date, through t: Date) -> [String] {
        let cal = Schedule.calendar
        // The day that holds the hour after the data ends.
        var day = cal.startOfDay(for: end + 3600), days: [String] = []
        while end < t, day <= t, let next = cal.date(byAdding: .day, value: 1, to: day) {
            days.append(date(of: day)); day = next
        }
        return days
    }

    /// Fetches the days at the same time (sending the saved ETag, so an unchanged day costs a 304),
    /// falling back to the saved copies. A day that has neither is left out.
    static func load(_ dates: [String], session: URLSession = .shared) async -> [String: ParsedFeeds] {
        await withTaskGroup(of: (String, ParsedFeeds?).self) { group in
            for date in dates { group.addTask { (date, await load(date, session: session)) } }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    private static func load(_ date: String, session: URLSession) async -> ParsedFeeds? {
        guard let url = url(date) else { return nil }
        let key = url.absoluteString
        var r = URLRequest(url: url)
        r.setValue(API.userAgent, forHTTPHeaderField: "User-Agent")
        if let resp = await ResponseCache.conditionalGet(r, session: session), let f = try? ParsedFeeds(api: resp.data) {
            ResponseCache.store(key, resp.data, validators: resp.validators)
            return f
        }
        return ResponseCache.lastGood(key).flatMap { try? ParsedFeeds(api: $0) }
    }
}
