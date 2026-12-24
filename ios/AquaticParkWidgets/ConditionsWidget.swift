import SwiftUI
import WidgetKit

@main
struct AquaticParkWidgets: WidgetBundle {
    var body: some Widget {
        ConditionsWidget()
        ScheduleLiveActivity()
    }
}

struct ConditionsEntry: TimelineEntry {
    var date: Date
    var glance: Glance
    var fahrenheit: Bool
    /// The tide from 6 hours before `date` to 18 hours after, for the strip along the bottom.
    var tide: [Point] = []

    static let tideBefore: TimeInterval = 6 * 3600, tideAfter: TimeInterval = 18 * 3600
    static func tide(_ all: [Point]?, at t: Date) -> [Point] {
        (all ?? []).filter { $0.t >= t - tideBefore - 600 && $0.t <= t + tideAfter + 600 }
    }
}

/// The widgets' timeline: the API's data at a time every 15 minutes for the next 12 hours. The
/// current and tide are predictions, so the widget stays right between reloads. It asks the API
/// again after an hour, when the API has new data.
struct ConditionsProvider: TimelineProvider {
    static var fahrenheit: Bool { Temperature.fahrenheit(saved: AppGroup.defaults.string(forKey: Temperature.key) ?? "") }

    func placeholder(in context: Context) -> ConditionsEntry {
        ConditionsEntry(date: .now, glance: .sample, fahrenheit: Self.fahrenheit, tide: .sampleTide)
    }

    func getSnapshot(in context: Context, completion: @escaping (ConditionsEntry) -> Void) {
        let feeds = LatestFeed.saved()
        let glance = feeds.current == nil ? Glance.sample : Glance(at: .now, feeds: feeds)
        completion(ConditionsEntry(date: .now, glance: glance, fahrenheit: Self.fahrenheit,
                                   tide: feeds.tide == nil ? .sampleTide : ConditionsEntry.tide(feeds.tide, at: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ConditionsEntry>) -> Void) {
        Task {
            let feeds = await LatestFeed.load(session: .shared)
            let now = Date.now, f = Self.fahrenheit
            let entries = Glance.entryDates(from: now, until: feeds.current?.last?.t)
                .map { ConditionsEntry(date: $0, glance: Glance(at: $0, feeds: feeds), fahrenheit: f,
                                      tide: ConditionsEntry.tide(feeds.tide, at: $0)) }
            // A minute after a failed check, as in the app; otherwise an hour.
            let next = now + (feeds.failed.contains("api") && feeds.current == nil ? 60 : 3600)
            completion(Timeline(entries: entries, policy: .after(next)))
        }
    }
}

struct ConditionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Conditions", provider: ConditionsProvider()) { entry in
            ConditionsWidgetView(entry: entry)
                .containerBackground(Color.black, for: .widget)
                .widgetURL(URL(string: "aquaticpark://current"))
        }
        .configurationDisplayName("Aquatic Park")
        .description("The current at Aquatic Park, with the water and the weather.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// A value after a small circle in its status color: the water quality's green or red, or the
/// AQI's EPA color. The value stays in the value color.
struct Dotted: View {
    let text: String
    let dot: Color?
    /// The "<"'s size, to suit the text around it.
    var lessThanSize: CGFloat = 9
    init(_ text: String, dot: Color?, lessThanSize: CGFloat = 9) { self.text = text; self.dot = dot; self.lessThanSize = lessThanSize }

    var body: some View {
        HStack(spacing: 3) {
            if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
            label.foregroundStyle(Palette.primary)
        }
    }

    /// "<10" with a smaller "<", so the number stands out.
    private var label: Text {
        guard text.hasPrefix("<") else { return Text(text) }
        return Text("<").font(.system(size: lessThanSize, weight: .semibold)).baselineOffset(lessThanSize / 6) + Text(text.dropFirst())
    }
}

/// A symbol in the label color and a value in the value color, close together.
struct SmallLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.foregroundStyle(Palette.secondary).imageScale(.small).fontWeight(.bold)
            configuration.title.foregroundStyle(Palette.primary)
        }
    }
}

extension [Point] {
    static var sampleTide: [Point] {
        let now = Date.now
        return Parsers.curveFromHiLo([Event(t: now - 4 * 3600, type: "L", v: 0.5), Event(t: now + 2.5 * 3600, type: "H", v: 5.6),
                                      Event(t: now + 9 * 3600, type: "L", v: 1.2)])
    }
}

extension Glance {
    /// Shown in the widget gallery, and before the app has saved any data.
    static var sample: Glance {
        let now = Date.now
        var g = Glance(at: now, feeds: ParsedFeeds())
        g.current = 1.3; g.kind = "Building flood"; g.tilt = 30; g.length = 0.8
        g.next = Event(t: now + 5400, type: "flood", v: 2.1)
        g.tide = 4.2; g.tideRising = true; g.nextTide = Event(t: now + 9000, type: "H", v: 5.6)
        g.quality = CitySample(value: "10", date: "2026-01-01", over: false); g.waterTempF = 56.5; g.airTempF = 61; g.windKt = 12; g.aqi = 38; g.windFrom = "WNW"
        return g
    }

    var currentColor: Color {
        switch direction { case 1: Palette.flood; case -1: Palette.ebb; default: Palette.primary }
    }
}

struct ConditionsWidgetView: View {
    let entry: ConditionsEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var g: Glance { entry.glance }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        case .systemMedium: medium
        default: small
        }
    }

    // MARK: - Lock screen

    /// The arrow over the speed. During a beach warning, "kt" moves beside the number
    /// and the warning goes under them. The arrow is smaller then, which moves the warning up to
    /// where the circle is wide enough for "Discharge".
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                arrow(size: g.warning == nil ? 26 : 16)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(g.current.map { String(format: "%.1f", abs($0)) } ?? "–")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                    if g.warning != nil { Text("kt").font(.system(size: 10)).foregroundStyle(.secondary) }
                }
                if let warning = g.warning {
                    Text(warning.short).font(.system(size: 9, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    Text("kt").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityLabel(accessibilitySummary)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                arrow(size: 18)
                Text(g.speedText ?? "No data").font(.headline).layoutPriority(1)
                if let warning = g.warning {
                    Spacer(minLength: 2)
                    // The triangle and the word, since the system's tint hides colors.
                    HStack(spacing: 2) {
                        Image(systemName: "exclamationmark.triangle.fill").imageScale(.small)
                        Text(warning.short)
                    }
                    .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            Text(g.kind ?? "Current").font(.subheadline)
            if let next = g.nextText { Text(next).font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    /// One line above the clock: "1.3 kt flood · slack 3:40 pm", with any beach warning first.
    private var inline: some View {
        ViewThatFits { ForEach(g.inlineTexts, id: \.self) { Text($0) } }
            .accessibilityLabel(accessibilitySummary)
    }

    // MARK: - Home screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 3) {
            currentSummary
            Spacer(minLength: 0)
            waterAndWind
            tideStrip
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// The speed and kind, then the next slack or peak. No arrow: the kind and color say the
    /// direction, and the room goes to the tide chart.
    private var currentSummary: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Aquatic Park").font(.caption).foregroundStyle(Palette.secondary)
            // The number large, then "kt" and the kind ("Dying ebb") small beside it, on up to two
            // lines, all in the ebb or flood color. That leaves room for the tide chart.
            // Centered on the number, so one or two lines of small text balance against its height.
            HStack(alignment: .center, spacing: 4) {
                Text(g.current.map { String(format: "%.1f", abs($0)) } ?? "–")
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .layoutPriority(1)
                // "kt building flood", all at one small size. Lowercase, as it reads on from the number.
                Text([g.current == nil ? nil : "kt", g.kind.map { $0.lowercased() } ?? "No data"].compactMap { $0 }.joined(separator: " "))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(kindColor)
            if let next = g.nextText {
                Text(next).font(.caption).foregroundStyle(Palette.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    /// The tide from 6 hours ago to 18 hours ahead, with a line at the entry's time.
    private var tideStrip: some View {
        // The medium size is twice as wide, so it shows twice as long: 24 hours instead of 12.
        let scale = family == .systemSmall ? 0.5 : 1
        return TideStrip(points: entry.tide, now: entry.date,
                         before: ConditionsEntry.tideBefore * scale, after: ConditionsEntry.tideAfter * scale)
            // The small size's chart fills the room that's left, within limits.
            .frame(minHeight: family == .systemSmall ? 30 : 40, maxHeight: family == .systemSmall ? 38 : 40)
            .accessibilityLabel(tideText.map { "Tide \($0)" } ?? "Tide")
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 16) {
                currentSummary
                VStack(alignment: .leading, spacing: 4) {
                    row("Water", g.waterTempF.map { Temperature.degrees($0, digits: 1, fahrenheit: entry.fahrenheit) })
                    if let warning = g.warning {
                        row("Beach", warning.short, dot: qualityColor)
                    } else {
                        row("Quality", g.qualityText, dot: qualityColor)
                    }
                    row("Wind", g.windKt.map { kt in [String(kt) + " kt", g.windFrom, g.windArrow].compactMap { $0 }.joined(separator: " ") })
                    // The tide is the chart along the bottom.
                    row("Air", g.aqi.map { "AQI \($0)" }, dot: aqiColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            tideStrip
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func row(_ label: String, _ value: String?, dot: Color? = nil) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.caption).foregroundStyle(Palette.secondary).frame(width: 46, alignment: .leading)
            Dotted(value ?? "–", dot: value == nil ? nil : dot)
                .font(.subheadline.weight(.medium)).foregroundStyle(value == nil ? Palette.secondary : Palette.primary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    /// Two short lines: the water temperature and its quality, then the wind and the air quality.
    private var waterAndWind: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                if let w = g.waterTempF {
                    Label { Text(Temperature.degrees(w, fahrenheit: entry.fahrenheit)) } icon: {
                        Image(systemName: "water.waves").foregroundStyle(Palette.waterTemp)
                    }
                }
                // The city's latest water quality sample, its dot green when it passed and red when it was over the limit.
                // A beach warning takes its place.
                if let warning = g.warning {
                    Dotted(warning.short, dot: qualityColor)
                } else if let q = g.quality {
                    Dotted("\(q.value) MPN", dot: qualityColor, lessThanSize: 7)
                }
            }
            HStack(spacing: 6) {
                if let kt = g.windKt { Label([String(kt) + " kt", g.windArrow].compactMap { $0 }.joined(separator: " "), systemImage: "wind") }
                if let aqi = g.aqi {
                    Dotted("AQI \(aqi)", dot: aqiColor)
                }
            }
        }
        .labelStyle(SmallLabelStyle())
        .font(.caption.weight(.medium))
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    /// "4.2 ft rising"
    private var tideText: String? {
        g.tide.map { String(format: "%.1f ft", $0) + (g.tideRising.map { $0 ? " rising" : " falling" } ?? "") }
    }

    // MARK: - Parts

    private var aqiColor: Color? { g.aqi.map { Palette.aqi(AirQualityCategory(aqi: Double($0))) } }

    private var qualityColor: Color? {
        if let warning = g.warning { return warning == .posted ? Palette.amber : Palette.red }
        return g.quality.map { $0.over ? Palette.red : Palette.green }
    }

    private var kindColor: Color { g.direction == 0 ? Palette.primary : g.currentColor }

    /// The Current tab's wavy arrow, on the lock screen sizes. The system tints it there, so it's
    /// drawn as a template.
    private func arrow(size: CGFloat) -> some View {
        let img = WavyArrow.image(direction: g.direction, color: UIColor(renderingMode == .fullColor ? g.currentColor : .white),
                                     size: size, tilt: g.tilt, length: g.length)
        return Image(uiImage: renderingMode == .fullColor ? img : img.withRenderingMode(.alwaysTemplate))
            .widgetAccentable()
            .accessibilityHidden(true)
    }

    private var accessibilitySummary: String {
        let warning = g.warning.map { "Beach warning: \($0.name)" }
        guard let speed = g.speedText else { return [warning, "No current data"].compactMap { $0 }.joined(separator: ", ") }
        return [warning, g.direction == 0 ? "Slack" : "\(g.kind ?? "") at \(speed)", g.nextText.map { "next: \($0)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// A small tide chart: the curve filled in the tide's color, from 6 hours before `now` to 18 after,
/// with a line at `now`.
struct TideStrip: View {
    let points: [Point]
    let now: Date
    var before: TimeInterval = ConditionsEntry.tideBefore
    var after: TimeInterval = ConditionsEntry.tideAfter

    var body: some View {
        Canvas { ctx, size in
            let points = points.filter { $0.t >= now - before - 600 && $0.t <= now + after + 600 }
            guard points.count > 1, let lo = points.map(\.v).min(), let hi = points.map(\.v).max() else { return }
            let t0 = now - before, t1 = now + after
            let span = max(hi - lo, 0.1)
            func x(_ t: Date) -> CGFloat { CGFloat(t.timeIntervalSince(t0) / t1.timeIntervalSince(t0)) * size.width }
            func y(_ v: Double) -> CGFloat { size.height - 2 - CGFloat((v - lo) / span) * (size.height - 4) }
            var line = Path()
            for (i, p) in points.enumerated() {
                let pt = CGPoint(x: x(p.t), y: y(p.v))
                if i == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
            }
            var fill = line
            fill.addLine(to: CGPoint(x: x(points.last!.t), y: size.height))
            fill.addLine(to: CGPoint(x: x(points.first!.t), y: size.height))
            fill.closeSubpath()
            ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4))
            ctx.fill(fill, with: .color(Palette.tide.opacity(0.35)))
            ctx.stroke(line, with: .color(Palette.tide), lineWidth: 1.5)
            let nx = x(now), ny = y(Parsers.interp(points, at: now))
            ctx.stroke(Path { $0.move(to: CGPoint(x: nx, y: 0)); $0.addLine(to: CGPoint(x: nx, y: size.height)) },
                       with: .color(Palette.primary.opacity(0.6)), lineWidth: 1)
            ctx.fill(Path(ellipseIn: CGRect(x: nx - 3, y: ny - 3, width: 6, height: 6)), with: .color(Palette.primary))
        }
    }
}
