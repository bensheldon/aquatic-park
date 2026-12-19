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

    /// Loads the bay data, or checks it again. The API rebuilds it every hour, and a conditional
    /// request means an unchanged file isn't downloaded again.
    func load() async {
        if isLoading { return }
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

    /// Always asks the API, with a conditional request.
    private nonisolated func fetch(_ url: String) async -> ResponseCache.Response? {
        guard let u = URL(string: url) else { return nil }
        var r = URLRequest(url: u)
        r.setValue(DashboardStore.userAgent, forHTTPHeaderField: "User-Agent")
        return await ResponseCache.conditionalGet(r, session: .shared)
    }
}
