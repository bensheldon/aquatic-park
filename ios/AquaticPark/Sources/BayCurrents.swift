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

/// Every current station in the bay, from the API's v1/bay.json (built hourly from NOAA;
/// see api/). Predictions cover about 3 days, so the map can show any time in them.
@MainActor @Observable
final class BayCurrentsStore {
    var stations: [BayStation] = []
    var predictions: [String: BayPrediction] = [:]
    var observed: [String: (Date, BayCurrent)] = [:]
    var isLoading = false


    func current(for s: BayStation, at t: Date) -> BayCurrent? {
        s.live ? observed[s.id]?.1 : predictions[s.id]?.current(at: t)
    }

    func load() async {
        if isLoading || !predictions.isEmpty { return }
        isLoading = true
        defer { isLoading = false }
        // Only the API's v1/bay.json: one request instead of ~130. No fallback to NOAA, which
        // blocks clients that fetch every station.
        if let base = BayCurrentsStore.apiBase { _ = await loadFromAPI(base) }
    }

    /// The published API's base URL (Info.plist APIBaseURL, or `-apiBaseURL`), used for the map in
    /// every build: fetching ~130 NOAA stations from each phone gets it blocked.
    nonisolated static var apiBase: URL? {
        let s = UserDefaults.standard.string(forKey: "apiBaseURL") ?? (Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String) ?? ""
        return URL(string: s).flatMap { $0.scheme == nil ? nil : $0 }
    }

    /// A response only counts if it parses with stations; otherwise the last good copy on disk.
    private func loadFromAPI(_ base: URL) async -> Bool {
        let url = base.appendingPathComponent("v1/bay.json").absoluteString
        var parsed: (stations: [BayStation], predictions: [String: BayPrediction])?
        if let r = await fetch(url), let p = try? BayParsers.api(r.data), !p.stations.isEmpty {
            ResponseCache.store(url, r.data, validators: r.validators)
            parsed = p
        } else if let d = ResponseCache.lastGood(url), let p = try? BayParsers.api(d), !p.stations.isEmpty {
            parsed = p
        }
        guard let parsed else { return false }
        stations = parsed.stations
        predictions = parsed.predictions
        return true
    }

    /// A copy saved in the last 15 minutes, or a conditional request to the API.
    private nonisolated func fetch(_ url: String) async -> ResponseCache.Response? {
        if let d = ResponseCache.fresh(url, maxAge: 15 * 60) {
            return ResponseCache.Response(data: d, validators: ResponseCache.validators(url), notModified: true)
        }
        guard let u = URL(string: url) else { return nil }
        var r = URLRequest(url: u)
        r.setValue(DashboardStore.userAgent, forHTTPHeaderField: "User-Agent")
        return await ResponseCache.conditionalGet(r, session: .shared)
    }
}
