import Foundation
import Observation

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
        API.base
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
        r.setValue(API.userAgent, forHTTPHeaderField: "User-Agent")
        return await ResponseCache.conditionalGet(r, session: .shared)
    }
}
