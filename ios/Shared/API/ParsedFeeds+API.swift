import Foundation

// MARK: - The Aquatic Park API (api/build.rb → v1/latest.json)

extension ParsedFeeds {
    /// Reads the published API. Every section is optional: a missing or unknown section leaves
    /// the app's previous data in place, so an older API never breaks a newer app.
    init(api data: Data) throws {
        self.init()
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.shape("not an object") }
        func points(_ any: Any?) -> [Point]? {
            (any as? [[String: Any]])?.compactMap { p in
                guard let ts = p["t"] as? String, let t = Parsers.isoTime(ts), let v = Parsers.double(p["v"]) else { return nil }
                return Point(t: t, v: v)
            }
        }
        func events(_ any: Any?) -> [Event]? {
            (any as? [[String: Any]])?.compactMap { p in
                guard let ts = p["t"] as? String, let t = Parsers.isoTime(ts), let type = p["type"] as? String,
                      let v = Parsers.double(p["v"]) else { return nil }
                return Event(t: t, type: type, v: v)
            }
        }
        if let t = o["tide"] as? [String: Any], let hl = events(t["hilo"]), !hl.isEmpty {
            tideHiLo = hl
            self.tide = Parsers.curveFromHiLo(hl)
        }
        if let cur = o["current"] as? [String: Any] {
            current = points(cur["curve"])
            currentEvents = events(cur["events"])
        }
        if let w = o["weather"] as? [String: Any] {
            hours = (w["hourly"] as? [[String: Any]])?.compactMap { p in
                guard let ts = p["t"] as? String, let t = Parsers.isoTime(ts), let temp = Parsers.double(p["temp"]) else { return nil }
                let dir = p["windDir"] as? String ?? "", kt = Parsers.double(p["windMph"]).map { String(Parsers.knots($0)) } ?? ""
                return HourForecast(t: t, temp: Int(temp.rounded()), wind: "\(dir) \(kt)".trimmingCharacters(in: .whitespaces),
                                    sky: p["sky"] as? String ?? "")
            }
            if let forecast = points(w["temperatureF"]) {
                tempF = Parsers.mergeTemps(observed: points(w["observedF"]) ?? [], forecast: forecast)
            }
            rainPct = points(w["rainChance"])
            windMph = points(w["windMph"])
            // Wind without gusts clears the last ones, which went with an older forecast.
            gustMph = points(w["windGustMph"]) ?? (windMph == nil ? nil : [])
            skyCover = points(w["skyCover"])
            airQuality = points(w["airQuality"])
        }
        if let q = o["quality"] as? [String: Any] {
            let status = q["cityStatus"] as? [String: Any]
            cityStatus = status?["status"] as? String
            cityStatusDate = status?["date"] as? String
            if let c = q["citySample"] as? [String: Any], let value = c["value"] as? String {
                citySample = CitySample(value: value, date: c["date"] as? String ?? "", over: c["over"] as? Bool ?? false)
            }
            citySamples = (q["citySamples"] as? [[String: Any]])?.compactMap { c in
                guard let value = c["value"] as? String, let date = c["date"] as? String else { return nil }
                return CitySample(value: value, date: date, over: c["over"] as? Bool ?? false)
            }
            if let s = q["surfrider"] as? [String: Any] {
                surfrider = SurfriderSample(value: Parsers.double(s["value"]), date: s["date"] as? String,
                                            over: s["over"] as? Bool ?? false, caution: s["caution"] as? Bool ?? false,
                                            stale: s["stale"] as? Bool ?? false)
            }
        }
        if let wt = o["waterTemp"] as? [String: Any] {
            waterTempF = Parsers.double((wt["latest"] as? [String: Any])?["v"])
            waterTempWhere = wt["name"] as? String
            waterTempHistory = points(wt["history"])
        }
        if let m = o["marineAlerts"] as? [String: Any] {
            advisories = (m["alerts"] as? [[String: Any]])?.compactMap { a in
                guard a["event"] as? String == "Small Craft Advisory", let starts = (a["starts"] as? String).flatMap(Parsers.isoTime),
                      let ends = (a["ends"] as? String).flatMap(Parsers.isoTime) else { return nil }
                return SmallCraftAdvisory(starts: starts, ends: ends)
            }
        }
        streamID = (o["webcam"] as? [String: Any])?["youtubeId"] as? String
        sources = (o["sources"] as? [[String: Any]])?.compactMap { s in
            guard let name = s["name"] as? String, let display = s["displayName"] as? String else { return nil }
            return ProviderSource(name: name, displayName: display, usage: s["usage"] as? String ?? "",
                                  fetchedAt: (s["fetchedAt"] as? String).flatMap(Parsers.isoTime))
        }
        failed = (o["failed"] as? [[String: Any]])?.compactMap { $0["feed"] as? String } ?? []
    }
}
