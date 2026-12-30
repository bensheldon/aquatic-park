import SwiftUI
import WidgetKit

struct ConditionsWidgetView: View {
    let entry: ConditionsEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    /// 80% of `.subheadline`, the smallest a value in the medium size gets.
    @ScaledMetric(relativeTo: .subheadline) private var smallestValue = 12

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
    /// where the circle is wide enough, with its age under it.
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
                    if let age = BeachStatus.shortAge(g.beach.days) { Text(age).font(.system(size: 8, weight: .medium)).lineLimit(1) }
                } else {
                    Text("kt").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityLabel(g.accessibilitySummary)
    }

    /// The speed and kind on one line, the next slack or peak, then the water and air quality.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            // The kind gets smaller before the speed does, so "building flood" fits the smallest iPhones.
            ViewThatFits(in: .horizontal) {
                speedAndKind(.headline, .subheadline)
                speedAndKind(.headline, .footnote)
                speedAndKind(.system(size: 16, weight: .semibold), .system(size: 12))
                speedAndKind(.system(size: 14, weight: .semibold), .system(size: 11))
            }
            if let next = g.nextText { Text(next).font(.subheadline).foregroundStyle(.secondary).minimumScaleFactor(0.7) }
            let quality = WaterAir(g)
            if quality.hasData {
                // Where it doesn't all fit, "AQI" gives way to its icon alone, then the text gets smaller. The age always stays.
                ViewThatFits(in: .horizontal) {
                    waterAndAir(quality, .caption, aqi: true)
                    waterAndAir(quality, .caption, aqi: false)
                    waterAndAir(quality, .system(size: 11), aqi: false)
                    waterAndAir(quality, .system(size: 10), aqi: false)
                    waterAndAir(quality, .system(size: 9), aqi: false)
                }
            }
        }
        .lineLimit(1)
        // The three lines fill the widget at the default text size, so a bigger one has no room.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(g.spokenWithWaterAir)
    }

    /// "2.3 kt dying ebb" after the arrow.
    private func speedAndKind(_ speed: Font, _ kind: Font) -> some View {
        HStack(spacing: 4) {
            arrow(size: 18)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(g.speedOrNoData).font(speed)
                if let name = g.kindAfterSpeed { Text(name).font(kind) }
            }
        }
    }

    private func waterAndAir(_ q: WaterAir, _ font: Font, aqi: Bool) -> some View {
        HStack(spacing: 6) {
            half(q.water, QualitySymbol.water)
            half(q.air, QualitySymbol.air, label: aqi && q.air.text != nil ? "AQI " : "")
        }
        .font(font.weight(.medium))
    }

    /// The icon and value. As on the watch, a bad result is cut out of a fill, so it stands out in one color.
    @ViewBuilder private func half(_ h: WaterAir.Half, _ symbol: String, label: String = "") -> some View {
        let full = renderingMode == .fullColor
        let content = HStack(spacing: 2) {
            if h.warning, let warning = g.warning {
                WarningIcon(warning: warning)
            } else {
                QualityIcon(symbol: symbol, color: full && !h.bad ? h.color : .primary)
            }
            Text(label + h.line)
        }
        if h.bad {
            content.padding(.horizontal, 4)
                .blendMode(.destinationOut)
                .background { RoundedRectangle(cornerRadius: 4, style: .continuous).fill(full ? h.color : .white) }
                .compositingGroup()
        } else {
            content.foregroundStyle(h.text == nil ? .secondary : .primary)
        }
    }

    /// One line above the clock: "1.3 kt flood · slack 3:40 pm", with any beach warning first.
    private var inline: some View {
        ViewThatFits { ForEach(g.inlineTexts, id: \.self) { Text($0) } }
            .accessibilityLabel(g.accessibilitySummary)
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
        .accessibilityLabel(g.accessibilitySummary)
    }

    /// The tide from 6 hours ago to 18 hours ahead, with a line at the entry's time.
    private var tideStrip: some View {
        // The medium size is twice as wide, so it shows twice as long: 24 hours instead of 12.
        let scale = family == .systemSmall ? 0.5 : 1
        return TideStrip(points: entry.tide, now: entry.date,
                         before: ConditionsEntry.tideBefore * scale, after: ConditionsEntry.tideAfter * scale)
            // The small size's chart fills the room that's left, within limits.
            .frame(minHeight: family == .systemSmall ? 30 : 40, maxHeight: family == .systemSmall ? 38 : 40)
            .accessibilityLabel(g.tideText.map { "Tide \($0)" } ?? "Tide")
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 16) {
                currentSummary
                VStack(alignment: .leading, spacing: 4) {
                    row("Water", g.waterTempF.map { Temperature.degrees($0, digits: 1, fahrenheit: entry.fahrenheit) })
                    if let warning = g.warning {
                        row("Beach", g.beach.shortText(), dot: g.qualityColor, symbol: warning.symbol, spoken: g.beach.sentence)
                    } else {
                        row("Quality", g.qualityText, short: g.quality.map { "\($0.value) MPN" }, dot: g.qualityColor, symbol: QualitySymbol.water, spoken: g.qualitySpoken)
                    }
                    row("Wind", g.windKt.map { kt in [String(kt) + " kt", g.windFrom, g.windArrow].compactMap { $0 }.joined(separator: " ") })
                    // The tide is the chart along the bottom.
                    row("Air", g.aqi.map { "AQI \($0)" }, dot: g.aqiColor, symbol: QualitySymbol.air, spoken: g.aqiSpoken)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            tideStrip
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// `short`: what to show where `value` doesn't fit.
    private func row(_ label: String, _ value: String?, short: String? = nil, dot: Color? = nil, symbol: String? = nil, spoken: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.caption).foregroundStyle(Palette.secondary).frame(width: 46, alignment: .leading)
            let content = quality(value ?? "–", color: value == nil ? nil : dot, symbol: symbol, spoken: spoken)
            Group {
                if label == "Beach" {
                    // The icon shrinks with the text, so a warning's age is never cut off.
                    ViewThatFits(in: .horizontal) {
                        content.font(.subheadline.weight(.medium))
                        ForEach([14, 13, 12, 11, 10], id: \.self) { content.font(.system(size: $0, weight: .medium)) }
                    }
                } else if let short, let value {
                    ViewThatFits(in: .horizontal) {
                        // As small as the text gets, unseen: it's how much room the whole value needs.
                        ZStack(alignment: .leading) {
                            HStack(spacing: 3) {
                                if let symbol, let dot { QualityIcon(symbol: symbol, color: dot).font(.subheadline.weight(.medium)) }
                                Dotted(value, dot: nil).font(.system(size: smallestValue, weight: .medium))
                            }
                            .hidden()
                            content.font(.subheadline.weight(.medium)).minimumScaleFactor(0.8).frame(idealWidth: 0, alignment: .leading)
                        }
                        quality(short, color: dot, symbol: symbol, spoken: spoken).font(.subheadline.weight(.medium)).minimumScaleFactor(0.6)
                    }
                } else {
                    content.font(.subheadline.weight(.medium)).minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(value == nil ? Palette.secondary : Palette.primary).lineLimit(1)
        }
    }

    /// A value after its icon in the status's color, or after a circle without a `symbol`.
    private func quality(_ text: String, color: Color?, lessThanSize: CGFloat = 9, symbol: String?, spoken: String?) -> some View {
        HStack(spacing: 3) {
            if let symbol, let color { QualityIcon(symbol: symbol, color: color) }
            Dotted(text, dot: symbol == nil ? color : nil, lessThanSize: lessThanSize)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken ?? text)
    }

    /// The water temperature, then its quality or the beach warning. Without the waves where it doesn't
    /// all fit, and then smaller, so the age is never cut off.
    private func waterLine(_ size: CGFloat? = nil, icon: Bool) -> some View {
        HStack(spacing: icon ? 6 : 5) {
            if let w = g.waterTempF {
                let temperature = Text(Temperature.degrees(w, fahrenheit: entry.fahrenheit))
                if icon {
                    Label { temperature } icon: { Image(systemName: "water.waves").foregroundStyle(Palette.waterTemp) }
                } else {
                    temperature
                }
            }
            // The latest water quality sample, its icon green when it passed, amber at Surfrider's caution level and red over the limit.
            // A beach warning takes its place.
            // Without a recent status from the city, the sample's age says how much to trust it.
            if let warning = g.beach.shortText() {
                quality(warning, color: g.qualityColor, symbol: g.warning?.symbol, spoken: g.beach.sentence)
            } else if let q = g.quality {
                quality(q.verdict == .poor || (g.beach.safe && q.verdict != .stale) ? "\(q.value) MPN" : g.qualityText ?? "", color: g.qualityColor, lessThanSize: 7, symbol: QualitySymbol.water, spoken: g.qualitySpoken)
            }
        }
        .font(size.map { .system(size: $0, weight: .medium) } ?? .caption.weight(.medium))
    }

    /// Two short lines: the water temperature and its quality, then the wind and the air quality.
    private var waterAndWind: some View {
        VStack(alignment: .leading, spacing: 1) {
            ViewThatFits(in: .horizontal) {
                waterLine(icon: true); waterLine(icon: false); waterLine(11, icon: false); waterLine(10, icon: false); waterLine(9, icon: false)
            }
            HStack(spacing: 6) {
                if let kt = g.windKt { Label([String(kt) + " kt", g.windArrow].compactMap { $0 }.joined(separator: " "), systemImage: "wind") }
                if let aqi = g.aqi {
                    quality("AQI \(aqi)", color: g.aqiColor, symbol: QualitySymbol.air, spoken: g.aqiSpoken)
                }
            }
        }
        .labelStyle(SmallLabelStyle())
        .font(.caption.weight(.medium))
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    // MARK: - Parts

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
}
