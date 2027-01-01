import Foundation

/// The conditions a picture shows. `json` makes them into the API's `v1/latest.json`, so the real
/// parser reads them. All of it is made up.
struct Sample: Equatable {
    enum Current: String, CaseIterable { case buildingEbb = "Building ebb", maxFlood = "Max flood", dyingFlood = "Dying flood", buildingFlood = "Building flood", slack = "Slack" }
    enum Water: String, CaseIterable { case good = "Good water", poor = "Poor water", highest = "Highest count", old = "Old sample", sameDay = "Same-day samples", none = "No sample" }
    enum Beach: String, CaseIterable { case safe = "Safe beach", posted = "Posted", discharge = "Sewage discharge", closed = "Closed", none = "No status" }
    enum Air: String, CaseIterable { case good = "Good air", moderate = "Moderate air", unhealthy = "Unhealthy air" }
    enum Data: String, CaseIterable { case online = "Online", offline = "Offline", none = "No data" }

    /// A small craft advisory: 11 am to 9 pm, 3 pm to 9 pm, or tomorrow from 3 am to 9 am.
    enum Advisory: String, CaseIterable { case none = "No advisory", now = "Advisory", later = "Advisory later", tomorrow = "Advisory tomorrow" }

    /// The wind now: 13 kt without gusts in the data, with gusts to 18 kt or barely above it, or 23 kt with gusts to 32 kt.
    enum Wind: String, CaseIterable { case plain = "No gusts", gusty = "Gusts", barely = "Gusts barely above the wind", strong = "Strong gusts" }

    var current = Current.buildingEbb
    var water = Water.good
    var beach = Beach.safe
    var air = Air.good
    var advisory = Advisory.none
    var wind = Wind.plain
    var data = Data.online
    var waterTemp = 58.6
    /// The low tides, in feet. They take turns.
    var lowTides = [0.3, 2.4]

    /// When the saved copy is from, while offline.
    static var savedAt: Date { FixedClock.now - 5 * 3600 }

    private static func iso(_ t: Date) -> String { ISO8601DateFormatter().string(from: t) }
    private static func day(_ ago: Int) -> String { DayFeed.date(of: FixedClock.now - Double(ago) * 86400) }

    /// Slacks and peaks, 3.1 hours apart, placed so that the current is in the right phase now.
    private var events: [(t: Date, type: String, v: Double)] {
        // Hours from now to a slack that an ebb follows.
        let slack: Double = switch current { case .buildingEbb: -1.9; case .maxFlood: 3.1; case .dyingFlood: 1.1; case .buildingFlood: -8.1; case .slack: 0 }
        let floods = [1.9, 2.4], ebbs = [-2.7, -1.6]
        return (-28...76).map { k in
            let kind = ((k % 4) + 4) % 4, turn = ((k / 4) % 2 + 2) % 2
            let t = FixedClock.now + (slack + Double(k) * 3.1) * 3600
            return switch kind { case 1: (t, "ebb", ebbs[turn]); case 3: (t, "flood", floods[turn]); default: (t, "slack", 0) }
        }
    }

    /// The API's JSON from `from` to `to`, in hours from now.
    func json(from: Double = -48, to: Double = 72) -> Foundation.Data {
        let now = FixedClock.now, start = now + from * 3600, end = now + to * 3600
        func series(every minutes: Double, _ f: (Double) -> Double) -> [[String: Any]] {
            stride(from: from, through: to, by: minutes / 60).map { h in ["t": Self.iso(now + h * 3600), "v": (f(h) * 100).rounded() / 100] }
        }
        let events = events
        func knots(_ h: Double) -> Double {
            let t = now + h * 3600
            guard let i = events.firstIndex(where: { $0.t > t }), i > 0 else { return 0 }
            let a = events[i - 1], b = events[i], f = t.timeIntervalSince(a.t) / b.t.timeIntervalSince(a.t)
            return a.type == "slack" ? b.v * sin(.pi / 2 * f) : a.v * cos(.pi / 2 * f)
        }
        func json(_ list: [(t: Date, type: String, v: Double)]) -> [[String: Any]] {
            list.filter { $0.t >= start - 6 * 3600 && $0.t <= end + 6 * 3600 }.map { ["t": Self.iso($0.t), "type": $0.type, "v": $0.v] }
        }
        // High tide about an hour before the slack that the ebb follows.
        let tides = events.enumerated().filter { $0.element.type == "slack" }.map { i, e in
            let high = i + 1 < events.count && events[i + 1].type == "ebb", big = (i / 4) % 2 == 0
            return (t: e.t - 3600, type: high ? "H" : "L", v: high ? (big ? 5.8 : 4.7) : lowTides[big ? 0 : 1])
        }
        let clock = Calendar(identifier: .gregorian).dateComponents(in: sfTimeZone, from: now)
        let pastHour = Double(clock.minute! * 60 + clock.second!) / 3600, sinceTwoTen = Double(clock.hour!) + pastHour - 14 - 1.0 / 6
        // The warmest at 3 pm.
        func daily(_ h: Double) -> Double { cos((h + sinceTwoTen - 0.8) / 24 * 2 * .pi) }
        let aqi: Double = switch air { case .good: 38; case .moderate: 72; case .unhealthy: 162 }
        // In mph. Gusts vary a little from hour to hour.
        func windMph(_ h: Double) -> Double { wind == .strong ? 21 + 7 * daily(h - 2) : 11 + 5 * daily(h - 2) }
        func gustMph(_ h: Double) -> Double { wind == .barely ? windMph(h) + 2.4 : windMph(h) * (1.42 + 0.05 * sin(h * 1.1)) }
        let hourly: [[String: Any]] = stride(from: from.rounded(.down) - pastHour, through: to, by: 1).map { h in
            ["t": Self.iso(now + h * 3600), "temp": Int((60 + 5 * daily(h)).rounded()), "windDir": "WNW",
             "windMph": Int(windMph(h).rounded()), "sky": h > 30 ? "Partly Cloudy" : "Mostly Sunny"]
        }
        var o: [String: Any] = [
            "version": 1, "generatedAt": Self.iso(now - 900), "fetchedAt": Self.iso(now - 900), "failed": [Any](),
            "tide": ["hilo": json(tides)],
            "current": ["curve": series(every: 10, knots), "events": json(events)],
            "waterTemp": ["name": "Pier 41", "latest": ["t": Self.iso(now), "v": waterTemp], "history": series(every: 60) { 58 + 0.6 * daily($0) }],
            "weather": ["hourly": hourly, "observedF": [Any](), "temperatureF": series(every: 60) { 60 + 5 * daily($0) },
                        "rainChance": series(every: 60) { $0 > 26 && $0 < 38 ? 45 : 5 }, "windMph": series(every: 60, windMph),
                        "skyCover": series(every: 60) { $0 > 26 ? 60 : 25 }, "airQuality": series(every: 60) { aqi + 4 * daily($0) }],
            "webcam": ["youtubeId": "sample"],
            "sources": [("tides", "NOAA CO-OPS", "Tides and currents", 0.25), ("weather", "National Weather Service", "Weather forecast", 0.25),
                        ("quality", "SFPUC", "Beach status and water quality samples", 0.25), ("air", "Open-Meteo", "Air quality", 0.25),
                        ("surfrider", "Surfrider Foundation", "Water quality samples", 20)].map {
                ["name": $0.0, "displayName": $0.1, "usage": $0.2, "fetchedAt": Self.iso(now - $0.3 * 3600)] },
        ]
        if wind != .plain, var weather = o["weather"] as? [String: Any] {
            weather["windGustMph"] = series(every: 60, gustMph)
            o["weather"] = weather
        }
        // Hours after midnight today.
        let advisories: [(Double, Double)] = switch advisory { case .none: []; case .now: [(11, 21)]; case .later: [(15, 21)]; case .tomorrow: [(27, 33)] }
        let midnight = Calendar(identifier: .gregorian).dateComponents(in: sfTimeZone, from: now).hour.map { now - (Double($0) + pastHour) * 3600 }!
        o["marineAlerts"] = ["zone": "PZZ530", "checkedAt": Self.iso(now - 900), "alerts": advisories.map {
            ["event": "Small Craft Advisory", "issued": Self.iso(midnight), "starts": Self.iso(midnight + $0.0 * 3600), "ends": Self.iso(midnight + $0.1 * 3600)] }]
        var quality: [String: Any] = [:]
        func sample(_ value: String, _ ago: Int, over: Bool = false) -> [String: Any] { ["value": value, "date": Self.day(ago), "over": over] }
        let samples: [[String: Any]] = switch water {
        case .good: [sample("31", 3), sample("<10", 10), sample("20", 17)]
        case .poor: [sample("246", 2, over: true), sample("31", 9), sample("<10", 16)]
        // The most the lab's test can count.
        case .highest: [sample(">24196", 12, over: true), sample("31", 19)]
        case .old: [sample("31", 16), sample("<10", 23)]
        case .sameDay: [sample("31", 3), sample("<10", 10), sample("20", 17)]
        case .none: []
        }
        quality["citySamples"] = samples
        if let first = samples.first { quality["citySample"] = first }
        let status: String? = switch beach { case .safe: "safe"; case .posted: "posted"; case .discharge: "discharge"; case .closed: "closed"; case .none: nil }
        // A sample that old goes with a status that hasn't been updated either.
        if let status { quality["cityStatus"] = ["status": status, "date": Self.day(water == .old ? 9 : 0)] }
        if water == .good || water == .poor { quality["surfrider"] = ["value": 20.0, "date": Self.day(6), "over": false, "caution": false, "stale": false] }
        // The city's sample from that day passed.
        if water == .sameDay { quality["surfrider"] = ["value": 262.0, "date": Self.day(3), "over": true, "caution": false, "stale": false] }
        o["quality"] = quality
        return try! JSONSerialization.data(withJSONObject: o)
    }

    var feeds: ParsedFeeds { data == .none ? ParsedFeeds() : try! ParsedFeeds(api: json()) }

    /// The API's `v1/bay.json`, with a few stations around the bay.
    var bay: Foundation.Data {
        let stations: [(String, Double, Double, Double, Double)] = [
            ("Golden Gate Bridge", 37.819, -122.478, 65, 1.3), ("Alcatraz Island, southwest", 37.818, -122.434, 85, 1), ("Alcatraz Island, north", 37.838, -122.425, 70, 0.8),
            ("Blossom Rock", 37.819, -122.400, 110, 0.8), ("Point Cavallo", 37.830, -122.470, 40, 0.9), ("Bay Bridge", 37.796, -122.377, 140, 0.9),
            ("Treasure Island", 37.832, -122.366, 75, 0.5), ("Angel Island, east", 37.863, -122.418, 330, 0.8), ("Raccoon Strait", 37.866, -122.443, 45, 0.9),
            ("Southampton Shoal", 37.900, -122.412, 345, 0.6), ("Hunters Point", 37.730, -122.340, 150, 0.6), ("Oakland Inner Harbor", 37.795, -122.300, 95, 0.4),
            ("San Bruno Shoal", 37.660, -122.310, 145, 0.5), ("Point San Pablo", 37.965, -122.435, 10, 1), ("Baker Beach", 37.800, -122.500, 40, 0.7)]
        let list: [[String: Any]] = stations.enumerated().map { i, s in
            ["id": "SAMPLE\(i + 1)", "name": s.0, "lat": s.1, "lon": s.2, "bin": 1, "floodDir": s.3, "ebbDir": (s.3 + 180).truncatingRemainder(dividingBy: 360),
             "events": events.filter { abs($0.t.timeIntervalSince(FixedClock.now)) < 60 * 3600 }.map { ["t": Self.iso($0.t), "type": $0.type, "v": $0.v * s.4] }]
        }
        return try! JSONSerialization.data(withJSONObject: ["stations": list])
    }
}
