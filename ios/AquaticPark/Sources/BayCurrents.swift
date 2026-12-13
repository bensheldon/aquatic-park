import Foundation
import Observation

/// A NOAA current station in SF Bay: either a prediction station (most of them) or one of the
/// PORTS real-time current meters, which report measured speed and direction.
struct BayStation: Identifiable, Equatable {
    var id: String
    var name: String
    var lat: Double
    var lon: Double
    var bin: String?
    var live: Bool
}

/// A current reading for the map: signed speed for predictions (+flood/-ebb), and the compass
/// direction the water is moving toward.
struct BayCurrent: Equatable {
    var knots: Double
    /// Degrees true, the direction the water flows toward.
    var toward: Double
    var flood: Bool
}

/// One prediction station's max/slack events and its mean flood/ebb directions.
struct BayPrediction: Equatable {
    var events: [Event]
    var floodDir: Double
    var ebbDir: Double

    /// Cosine interpolation between max flood, slack and max ebb (like the tide curve).
    func current(at t: Date) -> BayCurrent? {
        guard let i = events.firstIndex(where: { $0.t > t }), i > 0 else { return nil }
        let a = events[i - 1], b = events[i]
        let f = t.timeIntervalSince(a.t) / b.t.timeIntervalSince(a.t)
        let v = a.v + (b.v - a.v) * (1 - cos(.pi * f)) / 2
        return BayCurrent(knots: abs(v), toward: v >= 0 ? floodDir : ebbDir, flood: v >= 0)
    }
}

enum BayParsers {
    /// SF Bay: the Golden Gate out to Point Bonita, down to Dumbarton, up to Carquinez.
    static let latRange = 37.45...38.15, lonRange = -122.65 ... -122.1

    /// NOAA metadata station list (type=currentpredictions or currents) inside the bay, one per
    /// station (the shallowest bin).
    static func stations(_ data: Data, live: Bool) throws -> [BayStation] {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = o["stations"] as? [[String: Any]] else { throw ParseError.shape("no stations") }
        var seen = Set<String>()
        return list.compactMap { s in
            guard let id = s["id"] as? String, let lat = Parsers.double(s["lat"]), let lon = Parsers.double(s["lng"]),
                  latRange.contains(lat), lonRange.contains(lon), seen.insert(id).inserted else { return nil }
            return BayStation(id: id, name: s["name"] as? String ?? id, lat: lat, lon: lon,
                              bin: (s["currbin"] as? Int).map(String.init) ?? (s["currbin"] as? String), live: live)
        }
    }

    static func prediction(_ data: Data) throws -> BayPrediction {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cp = (o["current_predictions"] as? [String: Any])?["cp"] as? [[String: Any]], let first = cp.first else {
            throw ParseError.shape("no predictions")
        }
        let events: [Event] = cp.compactMap { p in
            guard let ts = p["Time"] as? String, let t = Parsers.gmtTime(ts), let type = p["Type"] as? String,
                  let v = Parsers.double(p["Velocity_Major"]) else { return nil }
            return Event(t: t, type: type, v: v)
        }
        return BayPrediction(events: events, floodDir: Parsers.double(first["meanFloodDir"]) ?? 0,
                             ebbDir: Parsers.double(first["meanEbbDir"]) ?? 180)
    }

    /// The API's v1/bay.json.
    static func api(_ data: Data) throws -> (stations: [BayStation], predictions: [String: BayPrediction]) {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = o["stations"] as? [[String: Any]] else { throw ParseError.shape("no stations") }
        var stations: [BayStation] = [], predictions: [String: BayPrediction] = [:]
        for s in list {
            guard let id = s["id"] as? String, let lat = Parsers.double(s["lat"]), let lon = Parsers.double(s["lon"]) else { continue }
            let events: [Event] = (s["events"] as? [[String: Any]] ?? []).compactMap { e in
                guard let ts = e["t"] as? String, let t = Parsers.isoTime(ts), let type = e["type"] as? String,
                      let v = Parsers.double(e["v"]) else { return nil }
                return Event(t: t, type: type, v: v)
            }
            guard !events.isEmpty else { continue }
            stations.append(BayStation(id: id, name: s["name"] as? String ?? id, lat: lat, lon: lon,
                                       bin: (s["bin"] as? Int).map(String.init), live: false))
            predictions[id] = BayPrediction(events: events, floodDir: Parsers.double(s["floodDir"]) ?? 0,
                                            ebbDir: Parsers.double(s["ebbDir"]) ?? 180)
        }
        return (stations, predictions)
    }

    /// PORTS real-time reading: speed (knots) and direction (degrees true, toward).
    static func observed(_ data: Data) throws -> (Date, BayCurrent) {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = (o["data"] as? [[String: Any]])?.last, let ts = d["t"] as? String, let t = Parsers.gmtTime(ts),
              let s = Parsers.double(d["s"]), let dir = Parsers.double(d["d"]) else { throw ParseError.shape("no data") }
        return (t, BayCurrent(knots: s, toward: dir, flood: true))
    }
}

/// Every current station in the bay, fetched directly from NOAA (prototype: ~130 requests,
/// run 12 at a time). Predictions cover a day around now so the map can show any time in it.
@MainActor @Observable
final class BayCurrentsStore {
    var stations: [BayStation] = []
    var predictions: [String: BayPrediction] = [:]
    var observed: [String: (Date, BayCurrent)] = [:]
    var isLoading = false

    private static let meta = "https://api.tidesandcurrents.noaa.gov/mdapi/prod/webapi/stations.json?type="
    private static let data = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter"

    func current(for s: BayStation, at t: Date) -> BayCurrent? {
        s.live ? observed[s.id]?.1 : predictions[s.id]?.current(at: t)
    }

    func load() async {
        if isLoading || !predictions.isEmpty { return }
        isLoading = true
        defer { isLoading = false }
        // The API's v1/bay.json: one request instead of ~130 (NOAA rate-limits the direct way).
        if let base = BayCurrentsStore.apiBase, await loadFromAPI(base) { return }
        await loadDirect()
    }

    /// The published API's base URL (Info.plist APIBaseURL, or `-apiBaseURL`), used for the map in
    /// every build: fetching ~130 NOAA stations from each phone gets it blocked.
    nonisolated static var apiBase: URL? {
        let s = UserDefaults.standard.string(forKey: "apiBaseURL") ?? (Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String) ?? ""
        return URL(string: s).flatMap { $0.scheme == nil ? nil : $0 }
    }

    private func loadFromAPI(_ base: URL) async -> Bool {
        guard let d = await fetch(base.appendingPathComponent("v1/bay.json").absoluteString),
              let parsed = try? BayParsers.api(d), !parsed.stations.isEmpty else { return false }
        stations = parsed.stations
        predictions = parsed.predictions
        return true
    }

    private func loadDirect() async {
        // Predictions only: live meters wouldn't stay live once this data comes from the hourly API.
        let pred = await fetch(Self.meta + "currentpredictions")
        stations = (try? BayParsers.stations(pred ?? Data(), live: false)) ?? []

        // Start of the SF day, minus 12 h: the URL (and so the cache key) only changes daily.
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let begin = Parsers.noaaBeginDate(hoursBack: 12, now: cal.startOfDay(for: Date())).replacingOccurrences(of: " ", with: "%20")
        await withTaskGroup(of: (String, BayPrediction?, (Date, BayCurrent)?).self) { group in
            var queue = stations[...]
            func enqueue() {
                guard let s = queue.popFirst() else { return }
                group.addTask {
                    if s.live {
                        let url = "\(Self.data)?station=\(s.id)&product=currents&date=latest&units=english&time_zone=gmt&format=json&application=aquatic_park"
                        let d = await self.fetch(url)
                        return (s.id, nil, d.flatMap { try? BayParsers.observed($0) })
                    }
                    let bin = s.bin.map { "&bin=\($0)" } ?? ""
                    let url = "\(Self.data)?station=\(s.id)\(bin)&product=currents_predictions&interval=max_slack&begin_date=\(begin)&range=72&units=english&time_zone=gmt&format=json&application=aquatic_park"
                    // One retry: NOAA sometimes drops a few of these parallel requests.
                    var p = await self.fetch(url).flatMap { try? BayParsers.prediction($0) }
                    if p == nil { p = await self.fetch(url).flatMap { try? BayParsers.prediction($0) } }
                    return (s.id, p, nil)
                }
            }
            for _ in 0..<4 { enqueue() }
            for await (id, p, o) in group {
                if let p { predictions[id] = p }
                if let o { observed[id] = o }
                enqueue()
            }
        }
    }

    /// The API copy is cached 15 minutes; direct NOAA responses 12 hours (predictions don't
    /// change, and ~130 requests at a time gets a client blocked). Only 200s are cached.
    private nonisolated func fetch(_ url: String) async -> Data? {
        let maxAge: TimeInterval = url.contains("tidesandcurrents.noaa.gov") ? 12 * 3600 : 15 * 60
        return try? await ResponseCache.data(url, maxAge: maxAge) {
            guard let u = URL(string: url) else { throw URLError(.badURL) }
            var r = URLRequest(url: u)
            r.setValue(DashboardStore.userAgent, forHTTPHeaderField: "User-Agent")
            let (d, resp) = try await URLSession.shared.data(for: r)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return d
        }
    }
}
