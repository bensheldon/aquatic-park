import Foundation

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
