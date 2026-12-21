import SwiftUI
import WidgetKit

@main
struct AquaticParkWidgets: WidgetBundle {
    var body: some Widget {
        ConditionsWidget()
    }
}

struct ConditionsEntry: TimelineEntry {
    var date: Date
    var glance: Glance
    var fahrenheit: Bool
}

/// The widgets' timeline: the API's data at a time every 15 minutes for the next 12 hours. The
/// current and tide are predictions, so the widget stays right between reloads. It asks the API
/// again after an hour, when the API has new data.
struct ConditionsProvider: TimelineProvider {
    static var fahrenheit: Bool { Temperature.fahrenheit(saved: AppGroup.defaults.string(forKey: Temperature.key) ?? "") }

    func placeholder(in context: Context) -> ConditionsEntry {
        ConditionsEntry(date: .now, glance: .sample, fahrenheit: Self.fahrenheit)
    }

    func getSnapshot(in context: Context, completion: @escaping (ConditionsEntry) -> Void) {
        let feeds = LatestFeed.saved()
        let glance = feeds.current == nil ? Glance.sample : Glance(at: .now, feeds: feeds)
        completion(ConditionsEntry(date: .now, glance: glance, fahrenheit: Self.fahrenheit))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ConditionsEntry>) -> Void) {
        Task {
            let feeds = await LatestFeed.load(session: .shared)
            let now = Date.now, f = Self.fahrenheit
            let entries = Glance.entryDates(from: now, until: feeds.current?.last?.t)
                .map { ConditionsEntry(date: $0, glance: Glance(at: $0, feeds: feeds), fahrenheit: f) }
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

extension Glance {
    /// Shown in the widget gallery, and before the app has saved any data.
    static var sample: Glance {
        let now = Date.now
        var g = Glance(at: now, feeds: ParsedFeeds())
        g.current = 1.3; g.kind = "Building flood"; g.tilt = 30; g.length = 0.8
        g.next = Event(t: now + 5400, type: "flood", v: 2.1)
        g.tide = 4.2; g.tideRising = true; g.nextTide = Event(t: now + 9000, type: "H", v: 5.6)
        g.waterTempF = 56.5; g.airTempF = 61; g.windKt = 12; g.windFrom = "WNW"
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

    /// The arrow over the speed.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                arrow(size: 26)
                Text(g.current.map { String(format: "%.1f", abs($0)) } ?? "–")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                Text("kt").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(accessibilitySummary)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                arrow(size: 18)
                Text(g.speedText ?? "No data").font(.headline)
            }
            Text(g.kind ?? "Current").font(.subheadline)
            if let next = g.nextText { Text(next).font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    /// One line above the clock: "1.3 kt flood · slack 3:40 pm".
    private var inline: some View {
        Text(inlineText)
    }

    private var inlineText: String {
        guard let speed = g.speedText else { return "Aquatic Park" }
        let current = g.direction == 0 ? "Slack" : "\(speed) \(g.direction > 0 ? "flood" : "ebb")"
        return [current, g.nextText?.lowercased()].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Home screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Current").font(.caption).foregroundStyle(Palette.secondary)
                Spacer()
                arrow(size: 28)
            }
            Spacer(minLength: 0)
            Text(g.speedText ?? "–")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.primary)
                .minimumScaleFactor(0.7)
            Text(g.kind ?? "No data").font(.subheadline.weight(.medium)).foregroundStyle(kindColor)
            if let next = g.nextText {
                Text(next).font(.caption).foregroundStyle(Palette.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var medium: some View {
        HStack(spacing: 16) {
            small
            VStack(alignment: .leading, spacing: 6) {
                row("Water", g.waterTempF.map { Temperature.degrees($0, digits: 1, fahrenheit: entry.fahrenheit) })
                row("Air", g.airTempF.map { Temperature.degrees($0, fahrenheit: entry.fahrenheit) })
                row("Wind", g.windKt.map { kt in [String(kt) + " kt", g.windFrom].compactMap { $0 }.joined(separator: " ") })
                row("Tide", tideText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption2).foregroundStyle(Palette.secondary)
            Text(value ?? "–").font(.subheadline.weight(.medium)).foregroundStyle(value == nil ? Palette.secondary : Palette.primary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    /// "4.2 ft rising"
    private var tideText: String? {
        g.tide.map { String(format: "%.1f ft", $0) + (g.tideRising.map { $0 ? " rising" : " falling" } ?? "") }
    }

    // MARK: - Parts

    private var kindColor: Color { g.direction == 0 ? Palette.primary : g.currentColor }

    /// The Current tab's wavy arrow. On the lock screen the system tints it, so it's drawn as a
    /// template there and in the current's color on the home screen.
    private func arrow(size: CGFloat) -> some View {
        let img = WavyArrow.image(direction: g.direction, color: UIColor(renderingMode == .fullColor ? g.currentColor : .white),
                                     size: size, tilt: g.tilt, length: g.length)
        return Image(uiImage: renderingMode == .fullColor ? img : img.withRenderingMode(.alwaysTemplate))
            .widgetAccentable()
            .accessibilityHidden(true)
    }

    private var accessibilitySummary: String {
        guard let speed = g.speedText else { return "No current data" }
        return [g.direction == 0 ? "Slack" : "\(g.kind ?? "") at \(speed)", g.nextText.map { "next: \($0)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }
}
