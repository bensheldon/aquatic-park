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
    var cityStatus: String?
    var citySample: CitySample?
    var surfrider: SurfriderSample?
    var waterTempF: Double?
    var waterTempWhere: String?
    var streamID: String = Parsers.fallbackStreamID
    var fetchedAt: Date?
    var failed: [String] = []
    var isLoading = false

    private static let noaa = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter"
    private static let nwsHourly = "https://api.weather.gov/gridpoints/MTR/85,107/forecast/hourly"
    private static let nwsGrid = "https://api.weather.gov/gridpoints/MTR/85,107"
    private static let nwsObs = "https://api.weather.gov/stations/SFOC1/observations?limit=100"
    private static let bwtf = "https://bwtf-sf.vercel.app/api/today/"
    private static let dataSF = "https://data.sf.gov/resource/v3fv-x3ux.json?source=BAY%23211_SL&analyte=ENTERO&$order=sample_date%20DESC&$limit=1"
    private static let streamLookup = "https://serc-live-webcam.ps-07f.workers.dev/embed"
    private static let waterTempStations = [("9414290", "Golden Gate"), ("9414750", "Alameda")]

    /// Generic UA: NWS asks every client to send one.
    static let userAgent = "AquaticParkSwim/1.0 (iOS)"

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    private func get(_ url: String) async throws -> Data {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var r = URLRequest(url: u)
        r.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/geo+json, application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: r)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw URLError(.badServerResponse) }
        return data
    }

    private func noaaGet(_ query: String) async throws -> Data {
        let q = query.replacingOccurrences(of: " ", with: "%20")
        return try await get("\(Self.noaa)?\(q)&units=english&time_zone=lst_ldt&format=json&application=aquatic_park_ios")
    }

    /// Fetches every feed in parallel. A failing feed keeps its previous data and is listed in `failed`.
    func refresh() async {
        if isLoading { return }
        isLoading = true
        defer { isLoading = false }
        let now = Date()
        let p = Window.pastHours, f = Window.futureHours
        // Highs/lows with 12h of margin each side so the cosine curve covers the whole window.
        let tideWin = "&begin_date=\(Parsers.noaaBeginDate(hoursBack: 36, now: now))&range=120"
        // Currents load a wider span (24 h back, 60 h ahead) so the detail view can scrub past the chart window.
        let curWin = "&begin_date=\(Parsers.noaaBeginDate(hoursBack: 24, now: now))&range=86"
        let cb = "station=SFB1205&bin=15&product=currents_predictions\(curWin)"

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

        var failed: [String] = []
        func mark(_ s: String) { if !failed.contains(s) { failed.append(s) } }

        if let d = await hiloD, let hl = try? Parsers.tideHiLo(d), !hl.isEmpty {
            tideHiLo = hl
            tide = Parsers.curveFromHiLo(hl)
        } else { mark("tides") }
        if let d = await curD, let c = try? Parsers.currentCurve(d) { current = c } else { mark("currents") }
        if let d = await ceD, let e = try? Parsers.currentEvents(d) { currentEvents = e } else { mark("currents") }
        if let d = await hourlyD, let h = try? Parsers.hourly(d) { hours = h } else { mark("weather") }
        if let d = await gridD, let g = try? Parsers.grid(d) {
            var temps = g.temps
            if let od = await obsD, let obs = try? Parsers.observations(od) {
                temps = Parsers.mergeTemps(observed: obs, forecast: temps)
            }
            tempF = temps
            rainPct = g.rain
            windMph = g.windMph
        } else { mark("weather") }
        if let d = await replayD, let s = try? Parsers.replayStatus(d) { cityStatus = s } else { mark("water") }
        if let d = await sfD, let s = try? Parsers.dataSF(d) { citySample = s } else { mark("water") }
        if let d = await srD, let s = try? Parsers.surfrider(d) { surfrider = s } else { mark("water") }
        if let d = await streamD, let html = String(data: d, encoding: .utf8), let id = Parsers.streamID(fromHTML: html) {
            streamID = id
        }
        let (temp, where_) = await wt
        waterTempF = temp
        waterTempWhere = where_

        self.failed = failed
        fetchedAt = Date()
    }

    /// First station with a reading in the last 3 h.
    private func waterTemperature(now: Date) async -> (Double?, String?) {
        for (id, name) in Self.waterTempStations {
            if let d = try? await noaaGet("station=\(id)&product=water_temperature&date=latest"),
               let v = (try? Parsers.waterTemp(d, now: now)) ?? nil {
                return (v, name)
            }
        }
        return (nil, nil)
    }
}
