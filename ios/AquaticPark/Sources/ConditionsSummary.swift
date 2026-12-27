import SwiftUI

/// The written summary under the webcam: the conditions at a time, and what changes next.
/// Pure, so tests can give it any data and time.
struct ConditionsSummary: Equatable {
    struct Inputs {
        var current: [Point] = []
        var currentEvents: [Event] = []
        var hours: [HourForecast] = []
        var tempF: [Point] = []
        var rainPct: [Point] = []
        /// Cloud cover, in percent.
        var skyCover: [Point] = []
        var windMph: [Point] = []
        var airQuality: [Point] = []
        var waterTempHistory: [Point] = []
        var citySamples: [CitySample] = []
        /// The city's beach status ("safe", "posted" and so on) and its day.
        var cityStatus: String?
        var cityStatusDate: String?
        /// Temperatures in °F, as the phone's measurement setting asks; otherwise °C.
        var fahrenheit = Temperature.fahrenheit
        /// The time is still ahead, so the temperatures say "Forecast".
        var ahead = false
        /// The real time, when the summary is for another one. The status's age never counts past it.
        var now: Date?
    }

    /// One paragraph per topic: a beach warning, current, sky and wind, temperatures, quality. Empty topics are left out.
    var paragraphs: [String]

    /// Below this speed (shown as 0.0 kt) the current counts as slack, as in the tab bar.
    static let slack = 0.05
    /// A chance of rain at or above this counts as rain expected.
    static let rainChance = 40.0
    /// How far ahead the summary looks for the next change.
    static let lookAhead: TimeInterval = 24 * 3600
    /// The wind counts as changed when it differs by this many knots.
    static let windChange = 5.0
    static let ktPerMph = 0.868976

    init(_ d: Inputs, at time: Date) {
        paragraphs = [
            Self.warningText(d, time),
            Self.currentText(d, time),
            [Self.waterTempText(d, time), Self.airTempText(d, time)].compactMap { $0 }.joined(separator: " "),
            Self.windText(d, time),
            [Self.skyText(d, time), Self.cloudText(d, time)].compactMap { $0 }.joined(separator: " "),
            [Self.qualityText(d, time), Self.aqiText(d, time)].compactMap { $0 }.joined(separator: " "),
        ].compactMap { $0 }.filter { !$0.isEmpty }
    }

    // MARK: - Current

    static func currentText(_ d: Inputs, _ time: Date) -> String? {
        guard let first = d.current.first, let last = d.current.last, time >= first.t, time <= last.t else { return nil }
        let v = Parsers.interp(d.current, at: time)
        let next = d.currentEvents.filter { $0.t > time }.sorted { $0.t < $1.t }
        if abs(v) < slack {
            guard let e = next.first(where: { $0.type != "slack" }) else { return "Current is slack." }
            return "Current is slack, turning to \(e.type) with a peak of \(kt(e.v)) at \(when(e.t, from: time))."
        }
        var s = "Current is \(v >= 0 ? "flooding" : "ebbing") at \(kt(v))"
        // The next event, then the one after it: a peak then a slack, or a slack then a peak.
        guard let e = next.first else { return s + "." }
        s += e.type == "slack" ? ", dying to slack at \(when(e.t, from: time))."
                               : ", building to max \(e.type) of \(kt(e.v)) at \(when(e.t, from: time))."
        if next.count > 1 {
            let f = next[1]
            s += f.type == "slack" ? " Next slack is at \(when(f.t, from: time))."
                                   : " Next max \(f.type) is \(kt(f.v)) at \(when(f.t, from: time))."
        }
        return s
    }

    // MARK: - Sky and wind

    static func skyText(_ d: Inputs, _ time: Date) -> String? {
        guard let hour = d.hours.last(where: { $0.t <= time }), time.timeIntervalSince(hour.t) <= 3600 else { return nil }
        let base = hour.sky.lowercased(), sky = base
        let raining = isRain(base) || chance(d.rainPct, at: time).map { $0 >= rainChance } == true
        // The whole forecast, not just the next day: rain is worth knowing about days ahead.
        let future = d.rainPct.filter { $0.t > time }.sorted { $0.t < $1.t }
        if raining {
            // When the rain stops.
            if let stop = future.first(where: { $0.v < rainChance }) {
                return "Weather is \(sky), with rain until \(when(stop.t, from: time))."
            }
            return "Weather is \(sky)."
        }
        guard let start = future.firstIndex(where: { $0.v >= rainChance }) else {
            guard let last = future.last else { return "Weather is \(sky)." }
            return "Weather is \(sky), with no rain expected through \(day(last.t, from: time))."
        }
        let end = future[start...].first(where: { $0.v < rainChance })
        let from = when(future[start].t, from: time)
        if let end {
            return "Weather is \(sky), with rain expected \(from) through \(day(end.t, from: future[start].t) == "today" ? clock(end.t) : when(end.t, from: time))."
        }
        return "Weather is \(sky), with rain expected from \(from)."
    }

    private static func isRain(_ sky: String) -> Bool {
        ["rain", "shower", "drizzle", "thunder"].contains { sky.contains($0) }
    }

    /// The value at a time, only if the series covers it.
    private static func chance(_ pts: [Point], at time: Date) -> Double? {
        guard let first = pts.first, let last = pts.last, time >= first.t, time <= last.t else { return nil }
        return Parsers.interp(pts, at: time)
    }

    /// "Cloud cover is 55%."
    static func cloudText(_ d: Inputs, _ time: Date) -> String? {
        chance(d.skyCover, at: time).map { "Cloud cover is \(Int($0.rounded()))%." }
    }

    static func windText(_ d: Inputs, _ time: Date) -> String? {
        guard let mph = chance(d.windMph, at: time) else { return nil }
        let now = mph * ktPerMph
        let change = d.windMph
            .filter { $0.t > time && $0.t <= time + lookAhead }
            .sorted { $0.t < $1.t }
            .first { abs($0.v * ktPerMph - now) >= windChange }
        // "out of the NNW ↘": where it comes from (NWS's direction), and an arrow for where it blows.
        let from = d.hours.last(where: { $0.t <= time })?.wind.split(separator: " ").first.map(String.init)
        let out = from.flatMap { f in Parsers.compassDegrees(f).map { " out of the \(f)\(nbsp)\(arrow(toward: $0 + 180))" } } ?? ""
        guard let change else { return "Wind is \(knots(now))\(out) for the next day." }
        let then = change.v * ktPerMph
        let verb = then > now ? "build" : "ease"
        return "Wind is \(knots(now))\(out) until \(when(change.t, from: time)), when it will \(verb) to \(knots(then))."
    }

    /// The nearest of eight arrows for a direction in degrees (0 is north, up).
    static func arrow(toward degrees: Double) -> String {
        let arrows = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
        let d = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return arrows[Int((d + 22.5) / 45) % 8]
    }

    // MARK: - Temperatures

    static func waterTempText(_ d: Inputs, _ time: Date) -> String? {
        // Only up to 3 hours after the data ends.
        guard let first = d.waterTempHistory.first, let last = d.waterTempHistory.last,
              time >= first.t, time <= last.t + 3 * 3600 else { return nil }
        return "\(d.ahead ? "Forecast water" : "Water") temperature is \(temperature(Parsers.interp(d.waterTempHistory, at: time), d, digits: 1))."
    }

    static func airTempText(_ d: Inputs, _ time: Date) -> String? {
        guard let t = chance(d.tempF, at: time) else { return nil }
        return "\(d.ahead ? "Forecast air" : "Air") temperature is \(temperature(t, d, digits: 0))."
    }

    /// The saved unit after tapping the °F/°C toggle: the other unit, or nil (follow the system)
    /// when the other unit is the system's own.
    static func toggledUnit(saved: Bool?, system: Bool) -> Bool? {
        let shown = saved ?? system
        return !shown == system ? nil : !shown
    }

    /// "59.5°F", or "15.3°C" when the phone uses metric. The data is in °F.
    static func temperature(_ f: Double, _ d: Inputs, digits: Int) -> String {
        let v = d.fahrenheit ? f : (f - 32) * 5 / 9
        return String(format: "%.\(digits)f", v) + (d.fahrenheit ? "°F" : "°C")
    }

    // MARK: - Quality

    static func beach(_ d: Inputs, _ time: Date) -> BeachStatus {
        BeachStatus(status: d.cityStatus, date: d.cityStatusDate, at: time, now: d.now ?? time)
    }

    /// "Beach warning: Unsafe, sewage discharge, as of today."
    static func warningText(_ d: Inputs, _ time: Date) -> String? {
        beach(d, time).sentence.map { $0 + "." }
    }

    /// "today", "1 day ago" or "5 days ago", for a yyyy-MM-dd date.
    private static func ago(_ date: String?, _ time: Date) -> String? {
        Parsers.sampledAgo(date, now: time).map { $0.replacingOccurrences(of: "Sampled ", with: "").replacingOccurrences(of: "d ago", with: "\(nbsp)days ago") }
            .map { $0.hasPrefix("1\(nbsp)") ? "1\(nbsp)day ago" : $0 }
    }

    static func qualityText(_ d: Inputs, _ time: Date) -> String? {
        guard let s = QualityBand.sample(d.citySamples, at: time) else { return nil }
        let tested = ago(s.date, time).map { "tested \($0)" } ?? "tested"
        // A sample that passed is only called good while the city says the beach is safe.
        let quality = s.over ? "poor at " : beach(d, time).safe ? "good at " : ""
        // "<10" is below what the test can measure: "under 10".
        let value = s.value.hasPrefix("<") ? "under " + s.value.dropFirst().trimmingCharacters(in: .whitespaces) : s.value
        return "Water quality is \(quality)\(value)\(nbsp)MPN, \(tested) by SFPUC."
    }

    static func aqiText(_ d: Inputs, _ time: Date) -> String? {
        guard let aqi = chance(d.airQuality, at: time) else { return nil }
        let name = AirQualityCategory(aqi: aqi).name.lowercased()
        // The summary never says "good" during a beach warning, so it can't be misread as the water.
        let category = name == "good" && beach(d, time).warning != nil ? "" : "\(name) at "
        return "Air quality is \(category)AQI\(nbsp)\(Int(aqi.rounded()))."
    }

    // MARK: - Formatting

    /// A non-breaking space, between a number and its unit so they stay on one line.
    static let nbsp = "\u{00A0}"
    static func kt(_ v: Double) -> String { String(format: "%.1f", abs(v)) + nbsp + "kt" }
    static func knots(_ v: Double) -> String { "\(Int(v.rounded()))\(nbsp)kt" }

    /// "12:35 pm", in San Francisco.
    static func clock(_ t: Date) -> String {
        clockFormatter.string(from: t).replacingOccurrences(of: " AM", with: nbsp + "am").replacingOccurrences(of: " PM", with: nbsp + "pm")
    }

    /// "12:35 pm" on the same day as `from`, "tomorrow at 2:00 am" on the next, "Sunday at 2:00 am" after that.
    static func when(_ t: Date, from: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: t)).day ?? 0
        switch days {
        case ...0: return clock(t)
        case 1: return "tomorrow at \(clock(t))"
        default: return "\(weekdayFormatter.string(from: t)) at \(clock(t))"
        }
    }

    /// "today", "tomorrow" or "Monday".
    static func day(_ t: Date, from: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: t)).day ?? 0
        switch days {
        case ...0: return "today"
        case 1: return "tomorrow"
        default: return weekdayFormatter.string(from: t)
        }
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "h:mm a"; return f
    }()
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEEE"; return f
    }()
}

extension ConditionsSummary.Inputs {
    @MainActor init(_ s: DashboardStore) {
        self.init(current: s.current, currentEvents: s.currentEvents, hours: s.hours, tempF: s.tempF, rainPct: s.rainPct, skyCover: s.skyCover,
                  windMph: s.windMph, airQuality: s.airQuality, waterTempHistory: s.waterTempHistory,
                  citySamples: s.citySamples.isEmpty ? (s.citySample.map { [$0] } ?? []) : s.citySamples,
                  cityStatus: s.cityStatus, cityStatusDate: s.cityStatusDate)
    }
}


/// The summary under the webcam, with a small time dial under it to see the summary at another
/// time. The dial works like the Bay tab's, but it's the Live tab's own: it doesn't move the
/// charts' selected time.
struct ConditionsSummaryView: View {
    let store: DashboardStore
    let now: Date
    /// The card (time and text), or the dial, which the Live tab pins above the tab bar.
    enum Part { case card, dial }
    var part: Part = .card
    /// The selected time, or nil to follow now. Owned by the Live tab, which shows the app's Back to
    /// now bar (in place of the tab bar) while it's set.
    @Binding var picked: Date?
    /// Goes up by one each time the user taps the Back to now bar.
    var backToNow = 0
    /// The °F/°C toggle's saved choice for the whole app: "F", "C", or empty to follow the phone's setting.
    @AppStorage(Temperature.key) private var savedUnit = ""
    private var fahrenheit: Bool { Temperature.fahrenheit(saved: savedUnit) }
    private var inputs: ConditionsSummary.Inputs {
        var d = ConditionsSummary.Inputs(store)
        d.fahrenheit = fahrenheit
        return d
    }
    @State private var scroll = ScrollPosition(edge: .leading)
    @State private var stopper = ScrollStopper()
    @State private var scrolling = false
    @State private var pph: CGFloat = 0
    /// The dial covers 12 h back to 36 h ahead of when the view appeared.
    @State private var opened = AppClock.now()
    private var bounds: ClosedRange<Date> {
        opened.addingTimeInterval(-Double(Window.pastHours) * 3600)...opened.addingTimeInterval(Double(Window.futureHours) * 3600)
    }
    /// The same time scale as every chart in the app (CurrentDetailView.spanHours).
    private static let hoursOnScreen = CurrentDetailView.spanHours

    var body: some View {
        switch part {
        case .card: card
        case .dial: dialBar
        }
    }

    /// The dial, pinned above the tab bar so it stays put while the text changes.
    private var dialBar: some View {
        let time = picked ?? now
        return dial(time: time, traveling: Scrub.isTraveling(time, now: now))
            // The hours are under the box.
            .box(top: 8, bottom: -TimeDial.underBox, coversCorners: true)
            // The dial is as far from the tab bar as the Bay tab's.
            .padding(.horizontal, BoxStyle.margin).padding(.top, 8 + BoxStyle.gap).padding(.bottom, 8)
            .background(Color.black)
            // Where the text is cut off as it scrolls, it ends in a box's rounded corners too.
            .overlay(alignment: .top) {
                BoxCorners(part: .bottom).fill(.black).frame(height: BoxStyle.radius)
                    .padding(.horizontal, BoxStyle.margin).offset(y: -BoxStyle.radius).allowsHitTesting(false)
            }
            // Not from `picked`: that's also nil when the dial coasts past now.
            .onChange(of: backToNow) { jumpToNow() }
            // Keep the dial on now as the clock moves.
            .onChange(of: now) { if picked == nil, !scrolling { scrollDial(to: now, follow: true) } }
    }

    private var card: some View {
        let time = picked ?? now
        let traveling = Scrub.isTraveling(time, now: now)
        var inputs = inputs
        inputs.ahead = Scrub.isAhead(time, now: now)
        inputs.now = now
        let summary = ConditionsSummary(inputs, at: time)
        return VStack(alignment: .leading, spacing: 10) {
            // The time on top, away from a thumb on the dial at the bottom of the screen.
            HStack {
                // The time in white (amber during time travel), the day in gray.
                (Text(Self.timeFormatter.string(from: time)).foregroundStyle(traveling ? Palette.travel : Palette.primary)
                 + Text(" · " + Self.dayFormatter.string(from: time)).foregroundStyle(Palette.secondary))
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                Spacer()
                unitToggle
            }
            if summary.paragraphs.isEmpty {
                Text("Waiting for data").foregroundStyle(Palette.secondary)
            }
            paragraphs(summary.paragraphs)
        }
        .font(.system(size: 15))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(BoxStyle.padding)
        .box()
        .accessibilityIdentifier("conditionsSummary")
    }

    /// "°F °C", the unit in use in white. Tapping switches, and saves the choice unless it's the phone's own.
    private var unitToggle: some View {
        Button {
            let saved: Bool? = savedUnit.isEmpty ? nil : savedUnit == "F"
            savedUnit = ConditionsSummary.toggledUnit(saved: saved, system: Temperature.systemFahrenheit).map { $0 ? "F" : "C" } ?? ""
        } label: {
            HStack(spacing: 6) {
                Text("°F").foregroundStyle(fahrenheit ? Palette.primary : Palette.secondary)
                Text("°C").foregroundStyle(fahrenheit ? Palette.secondary : Palette.primary)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .accessibilityLabel("Temperature unit")
        .accessibilityValue(fahrenheit ? "Fahrenheit" : "Celsius")
    }

    private func dial(time: Date, traveling: Bool) -> some View {
        GeometryReader { geo in
            // Whole points, as on the Bay tab: a size change moves the scroll view and stops a fling.
            let pph = geo.size.width.rounded() / Self.hoursOnScreen
            let half = Self.hoursOnScreen / 2 * 3600
            ZStack {
                TimeDial(marker: time, range: time.addingTimeInterval(-half)...time.addingTimeInterval(half),
                         markerColor: traveling ? Palette.travel : .white)
                    .allowsHitTesting(false)
                ScrollView(.horizontal) {
                    Color.clear.contentShape(Rectangle())
                        .frame(width: CGFloat(bounds.upperBound.timeIntervalSince(bounds.lowerBound) / 3600) * pph + geo.size.width,
                               height: geo.size.height)
                        .onTapGesture(count: 2) { jumpToNow() }
                        .background(stopper.finder)
                }
                .scrollIndicators(.hidden)
                .scrollPosition($scroll)
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                    guard scrolling, pph > 0 else { return }
                    let t = bounds.lowerBound.addingTimeInterval(Double(x / pph) * 3600)
                    picked = Scrub.isTraveling(t, now: AppClock.now()) ? t : nil
                }
                .onScrollPhaseChange { _, phase in scrolling = phase == .interacting || phase == .decelerating }
            }
            .onAppear { self.pph = pph; scrollDial(to: picked ?? AppClock.now(), follow: picked == nil) }
            .onChange(of: pph) { self.pph = pph; scrollDial(to: picked ?? AppClock.now(), follow: picked == nil) }
        }
        // The same height as the Bay tab's dial.
        .frame(height: 52)
        .sensoryFeedback(.selection, trigger: Int(time.timeIntervalSince1970 / 3600))
    }

    private func jumpToNow() {
        scrolling = false
        stopper.stop()
        scrollDial(to: AppClock.now(), follow: true)
    }

    private func scrollDial(to t: Date, follow: Bool) {
        scrolling = false
        let clamped = min(max(t, bounds.lowerBound), bounds.upperBound)
        picked = follow ? nil : clamped
        guard pph > 0 else { return }
        scroll.scrollTo(x: CGFloat(clamped.timeIntervalSince(bounds.lowerBound) / 3600) * pph)
    }

    private func paragraphs(_ ps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ps, id: \.self) { p in
                Text(SummaryStyle.styled(p)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "h:mm a"; return f
    }()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEEE, MMM d"; return f
    }()
}


/// Colors for the summary's text, matching the rest of the app: the sentence in the secondary
/// color, and each value in its data color (flood blue, ebb green,
/// wind, air and water temperature, water quality, AQI).
enum SummaryStyle {
    private static let nb = "\u{00A0}"

    static func styled(_ text: String) -> AttributedString {
        var a = AttributedString(text)
        a.foregroundColor = Palette.secondary
        func paint(_ pattern: String, _ color: (String) -> Color) {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return }
            for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                // The value is group 1 if there is one, else the whole match. Other groups are (?:…).
                let r = m.numberOfRanges > 1 ? m.range(at: 1) : m.range
                guard let sr = Range(r, in: text), let lo = AttributedString.Index(sr.lowerBound, within: a),
                      let hi = AttributedString.Index(sr.upperBound, within: a) else { continue }
                a[lo..<hi].foregroundColor = color(String(text[sr]))
                a[lo..<hi].font = .system(size: 15, weight: .semibold)
            }
        }
        let kt = "[0-9.]+\(nb)kt"
        // An event's time goes with it: "slack at 8:42 pm", "max ebb of 1.9 kt at 10:32 am". The
        // "Next …" sentence after it stays plain.
        let at = "(?: at (?:tomorrow at |[A-Z][a-z]+ at )?[0-9]{1,2}:[0-9]{2}\(nb)(?:am|pm))?"
        // The current: its direction word and speed in flood blue or ebb green.
        paint("(flooding at \(kt)|max flood of \(kt)\(at)|turning to flood)", { _ in Palette.flood })
        paint("(ebbing at \(kt)|max ebb of \(kt)\(at)|turning to ebb)", { _ in Palette.ebb })
        paint("(?<!Next )(slack\(at))", { _ in Palette.primary })
        // Wind now; the change later in the sentence stays plain.
        paint("Wind is ([0-9]+\(nb)kt(?: out of the [A-Z]+\(nb).)?)", { _ in Palette.wind })
        // Temperatures.
        paint("[Ww]ater temperature is ([0-9.]+°[FC])", { _ in Palette.waterTemp })
        paint("[Aa]ir temperature is ([0-9.]+°[FC])", { _ in Palette.tempLabel })
        // The sky, in the primary color: "Weather is partly cloudy, …".
        paint("Weather is ([^,.]+)", { _ in Palette.primary })
        // Rain: "rain expected tomorrow", or just "rain" in "with rain until 4:00 pm".
        paint("(rain expected(?: (?:from )?(?:tomorrow|[A-Z][a-z]+day))?|rain(?= until))", { _ in Palette.rainLabel })
        // A beach warning, in its status color.
        for w in BeachWarning.allCases { paint("^(\(w.sentence))(?:, as of [^.]+)?\\.$", { _ in w.color }) }
        // Water quality: green when good, red when poor, and otherwise plain.
        paint("Water quality is ((?:under )?[0-9.]+\(nb)MPN)", { _ in Palette.primary })
        paint("(good at [^,]+MPN)", { _ in Palette.green })
        paint("(poor at [^,]+MPN)", { _ in Palette.red })
        // AQI in its category's color.
        paint("((?:(?:good|moderate|unhealthy[a-z ]*|very unhealthy|hazardous) at )?AQI\(nb)[0-9]+)", { v in
            let n = Double(v.components(separatedBy: nb).last ?? "") ?? 0
            return Palette.aqi(AirQualityCategory(aqi: n))
        })
        return a
    }
}
