import SwiftUI
import WidgetKit

/// The water quality over the air quality, for the small slot. A bad result fills its half.
/// The water's half is a little taller, for the sample's age under its number.
struct WaterAirView: View {
    let glance: Glance
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.isLuminanceReduced) private var dimmed
    private var full: Bool { renderingMode == .fullColor }

    /// The only text under 12 points, with a warning's word where the circle is too narrow: at 7 its letters run together, and 9 nearly touches the edge at 40 mm.
    private static let ageSize: CGFloat = 8
    private static let iconWidth: CGFloat = 9.5, iconGap: CGFloat = 1.5
    /// A digit's height, as a share of its font's size.
    private static let cap: CGFloat = 0.705

    var body: some View {
        let halves = WaterAir(glance)
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height), split: CGFloat = 1.5, share = Self.share(halves.water, d), waterHeight = d * share - split / 2
            VStack(spacing: split) {
                half(halves.water, d, .top) { water(halves.water, d, waterHeight) }.frame(height: waterHeight).clipped()
                half(halves.air, d, .bottom) { air(halves.air, d, share) }.frame(height: d - split - waterHeight).clipped()
            }
            .frame(width: d, height: d).clipShape(Circle())
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WaterAir.spoken(glance))
    }

    @ViewBuilder private func half(_ h: WaterAir.Half, _ d: CGFloat, _ edge: Alignment, @ViewBuilder _ content: () -> some View) -> some View {
        if h.bad {
            // The value is cut out of the fill, because a tinted face would draw both in one color.
            ZStack {
                Rectangle().fill(full ? h.color : .white).opacity(dimmed ? 0.8 : 1)
                content().blendMode(.destinationOut)
            }
            .compositingGroup().widgetAccentable()
        } else {
            ZStack {
                // Faces draw this as a circle, so each half shows its part of a whole one.
                Color.clear.overlay(alignment: edge) { AccessoryWidgetBackground().frame(width: d, height: d) }
                content().foregroundStyle(full ? h.color : .white).widgetAccentable()
            }
        }
    }

    /// The number, with the sample's age right under it, both placed up from the bottom of the half.
    @ViewBuilder private func water(_ h: WaterAir.Half, _ d: CGFloat, _ height: CGFloat) -> some View {
        let compact = d < 49
        if h.warning {
            let ageHeight = h.age == nil ? 0 : Self.ageSize * Self.cap, bottom: CGFloat = h.age == nil ? (compact ? 3.3 : 5.3) : compact ? 1.6 : 2.6
            let baseline = height - bottom - ageHeight - (h.age == nil ? 0 : compact ? 1.4 : 2.2)
            let text = h.text ?? "", size = Self.warningSize(text) { Self.chord(baseline - $0 + 0.8, d) }
            Text(text).font(boldFont(size)).tracking(-0.6).fixedSize().position(x: d / 2, y: baseline - size * Self.cap / 2)
            if let age = h.age {
                Text(age).font(.system(size: Self.ageSize, weight: .bold)).fixedSize().position(x: d / 2, y: height - bottom - ageHeight / 2)
            }
        } else if let age = h.age {
            let text = h.text ?? "–", faint = h.text == nil && !full
            let ageHeight = Self.ageSize * Self.cap, bottom: CGFloat = compact ? 2.1 : 2.6
            let baseline = height - bottom - ageHeight - (compact ? 1.7 : 2.2)
            let fit = Self.fit(text, compact) { Self.chord(baseline - $0 + 0.8, d) - 1.5 }
            value(text, fit, QualitySymbol.water, d, y: baseline - fit.size * Self.cap / 2).opacity(faint ? 0.6 : 1)
            Text(age).font(.system(size: Self.ageSize, weight: .bold)).fixedSize().opacity(faint ? 0.85 : 1)
                .position(x: d / 2, y: height - bottom - ageHeight / 2)
        } else {
            value("–", (compact ? smallestText : 15, true), QualitySymbol.water, d, y: height / 2 + 1).opacity(full ? 1 : 0.6)
        }
    }

    private func air(_ h: WaterAir.Half, _ d: CGFloat, _ share: CGFloat) -> some View {
        let compact = d < 49, top: CGFloat = compact ? 2.4 : 3, start = d * share + 0.75 + top, text = h.text ?? "–"
        let fit = Self.fit(text, compact) { Self.chord(d - start - $0 + 0.8, d) - 1 }
        return value(text, fit, QualitySymbol.air, d, y: top + fit.size * Self.cap / 2).opacity(h.text == nil && !full ? 0.6 : 1)
    }

    private func value(_ text: String, _ fit: (size: CGFloat, icon: Bool), _ symbol: String, _ d: CGFloat, y: CGFloat) -> some View {
        HStack(spacing: Self.iconGap) {
            if fit.icon { QualitySymbol.image(symbol).font(.system(size: 8.5, weight: .bold)).frame(width: Self.iconWidth) }
            Text(text).font(boldFont(fit.size))
        }
        .fixedSize().position(x: d / 2, y: y)
    }

    /// The water's share of the circle. On small watches a warning gets a little more, as its word
    /// needs the circle's width.
    private static func share(_ water: WaterAir.Half, _ d: CGFloat) -> CGFloat { water.warning && d < 49 ? 0.61 : 0.565 }

    /// The biggest size a warning's word fits at, so the circle never cuts it off.
    private static func warningSize(_ text: String, room: (CGFloat) -> CGFloat) -> CGFloat {
        [smallestText, 11, 10].first { size in
            (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width - 0.6 * CGFloat(text.count) <= room(size * cap)
        } ?? 9
    }

    /// How wide the circle is, this far in from its top or bottom.
    private static func chord(_ y: CGFloat, _ d: CGFloat) -> CGFloat { 2 * max(0, y * (d - y)).squareRoot() }

    /// The biggest text that fits with its icon, or else without it. `room` takes the digits' height.
    private static func fit(_ text: String, _ compact: Bool, room: (CGFloat) -> CGFloat) -> (size: CGFloat, icon: Bool) {
        let sizes: [CGFloat] = compact ? [smallestText] : [15, 14, 13, smallestText]
        func fits(_ size: CGFloat, _ extra: CGFloat) -> Bool {
            (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width + extra <= room(size * cap)
        }
        if let size = sizes.first(where: { ($0 > smallestText || compact) && fits($0, iconWidth + iconGap) }) { return (size, true) }
        return (sizes.first { fits($0, 0) } ?? smallestText, false)
    }
}
