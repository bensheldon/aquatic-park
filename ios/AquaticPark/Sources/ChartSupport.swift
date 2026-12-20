import SwiftUI

/// Colors from the Android InfoBar / CurrentSidebar.
enum Palette {
    static func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: a)
    }
    /// Text comes in two colors only: primary for values and titles, secondary for labels,
    /// axis ticks and anything that's waiting or out of date.
    static let primary = rgb(0xF0, 0xF0, 0xF0)
    static let secondary = rgb(0x9A, 0x9A, 0x9A)
    static let secondaryUIColor = UIColor(red: 0x9A / 255.0, green: 0x9A / 255.0, blue: 0x9A / 255.0, alpha: 1)
    static let tide = rgb(0x3A, 0x6F, 0xF0)
    static let tideLabel = rgb(0x9C, 0xB8, 0xFF)
    static let ebb = rgb(0x5C, 0xD6, 0x9A)
    static let flood = rgb(0x5A, 0xB8, 0xFF)
    static let temp = rgb(0xFF, 0x7A, 0x6B)
    static let tempLabel = rgb(0xFF, 0x9A, 0x8C)
    static let rain = rgb(0x5A, 0xB8, 0xFF, 150.0 / 255)
    static let wind = rgb(0x86, 0xA8, 0xFF)
    /// The scrub marker while time traveling (white means "now").
    static let travel = rgb(0xFF, 0xC8, 0x3C)
    static let waterTemp = rgb(0x3D, 0x6B, 0xFF)
    static let rainLabel = rgb(0x8C, 0xC8, 0xFF)
    static let green = rgb(0x46, 0xA7, 0x58)
    static let amber = rgb(0xF5, 0xA6, 0x23)
    static let red = rgb(0xE5, 0x48, 0x4D)
    static let divider = Color.white.opacity(60.0 / 255)
    static let grid = Color.white.opacity(28.0 / 255)
    static let card = Color.white.opacity(0.06)

    /// The EPA's color for each AQI category, softened for a dark background.
    static func aqi(_ c: AirQualityCategory) -> Color {
        switch c {
        case .good: green
        case .moderate: rgb(0xF2, 0xD3, 0x3B)
        case .sensitive: amber
        case .unhealthy: red
        case .veryUnhealthy: rgb(0xB0, 0x6B, 0xD9)
        case .hazardous: rgb(0xA0, 0x3A, 0x4E)
        }
    }
}

/// The app's temperature unit. The data is in °F. It's °F when the phone's measurement system is
/// US and °C otherwise, unless the °F/°C toggle under the Live tab's summary saved the other one.
/// Views that show a temperature read `@AppStorage(Temperature.key)` so they redraw when it changes.
enum Temperature {
    static let key = "temperatureUnit"
    static let systemFahrenheit = Locale.current.measurementSystem == .us

    /// The saved choice: "F", "C", or empty to follow the phone.
    static func fahrenheit(saved: String) -> Bool { saved.isEmpty ? systemFahrenheit : saved == "F" }
    static var fahrenheit: Bool { fahrenheit(saved: UserDefaults.standard.string(forKey: key) ?? "") }

    /// A °F value in the app's unit.
    static func value(_ f: Double, fahrenheit: Bool = Temperature.fahrenheit) -> Double { fahrenheit ? f : (f - 32) * 5 / 9 }

    /// "54°F" or "12°C", in the app's unit. The unit always shows.
    static func degrees(_ f: Double, digits: Int = 0, fahrenheit: Bool = Temperature.fahrenheit) -> String {
        String(format: "%.\(digits)f", value(f, fahrenheit: fahrenheit)) + (fahrenheit ? "°F" : "°C")
    }
}

/// Maps times in the chart window to x positions.
struct TimeAxis {
    let t0: Date, t1: Date, left: CGFloat, right: CGFloat
    init(now: Date, left: CGFloat, right: CGFloat) {
        let r = Window.range(now: now)
        t0 = r.lowerBound; t1 = r.upperBound; self.left = left; self.right = right
    }
    init(range r: ClosedRange<Date>, left: CGFloat, right: CGFloat) {
        t0 = r.lowerBound; t1 = r.upperBound; self.left = left; self.right = right
    }
    func x(_ t: Date) -> CGFloat {
        left + (right - left) * CGFloat(t.timeIntervalSince(t0) / t1.timeIntervalSince(t0))
    }
    func contains(_ t: Date) -> Bool { t >= t0 && t <= t1 }

    /// Whole hours in the window whose SF hour-of-day passes `filter`.
    func hours(where filter: (Int) -> Bool) -> [(Date, Int)] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = sfTimeZone
        var start = cal.dateInterval(of: .hour, for: t0)!.start
        var out: [(Date, Int)] = []
        while start <= t1 {
            let hr = cal.component(.hour, from: start)
            if start >= t0 && filter(hr) { out.append((start, hr)) }
            start += 3600
        }
        return out
    }
}

private let weekdayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = sfTimeZone
    f.dateFormat = "EEE"
    return f
}()

func hourTickLabel(_ t: Date, _ hr: Int) -> String {
    if hr == 0 { return weekdayFormatter.string(from: t) }
    if hr == 12 { return "12p" }
    return hr < 12 ? "\(hr)a" : "\(hr - 12)p"
}

extension GraphicsContext {
    /// Text with a soft dark halo so it reads over lines and fills.
    func haloText(_ s: String, at p: CGPoint, anchor: UnitPoint = .center, color: Color, size: CGFloat = 12, weight: Font.Weight = .regular) {
        // The label with its dark ring, drawn once into an image and kept, so a scroll frame only
        // copies an image. Laying the text out again (five times, for the ring) every frame was the
        // biggest cost of scrolling the charts.
        // Canvas draws on the main thread.
        let img = MainActor.assumeIsolated { HaloTextCache.image(s, color: color, size: size, weight: weight) }
        let origin = CGPoint(x: p.x - img.size.width * anchor.x, y: p.y - img.size.height * anchor.y)
        draw(Image(uiImage: img), in: CGRect(origin: origin, size: img.size))
    }

    /// Dashed line marking the real now while time traveling.
    func nowLine(x: CGFloat, top: CGFloat, bottom: CGFloat) {
        var p = Path()
        p.move(to: CGPoint(x: x, y: top)); p.addLine(to: CGPoint(x: x, y: bottom))
        stroke(p, with: .color(.white.opacity(0.45)), lineWidth: 1)
    }

    /// The scrub marker: solid white at now, dashed amber while time traveling.
    func marker(from a: CGPoint, to b: CGPoint, traveling: Bool) {
        var p = Path(); p.move(to: a); p.addLine(to: b)
        stroke(p, with: .color(traveling ? Palette.travel : .white),
               style: StrokeStyle(lineWidth: traveling ? 2 : 1.5, lineCap: .round, dash: traveling ? [6, 4] : []))
    }

    func vLine(x: CGFloat, top: CGFloat, bottom: CGFloat, color: Color, width: CGFloat = 1) {
        var p = Path()
        p.move(to: CGPoint(x: x, y: top)); p.addLine(to: CGPoint(x: x, y: bottom))
        stroke(p, with: .color(color), lineWidth: width)
    }

    func hLine(y: CGFloat, left: CGFloat, right: CGFloat, color: Color, width: CGFloat = 1) {
        var p = Path()
        p.move(to: CGPoint(x: left, y: y)); p.addLine(to: CGPoint(x: right, y: y))
        stroke(p, with: .color(color), lineWidth: width)
    }

    /// Day lines (midnight) and lighter grid lines, with labels under the chart.
    func timeGrid(_ axis: TimeAxis, top: CGFloat, bottom: CGFloat, labelY: CGFloat, every: (Int) -> Bool) {
        for (t, hr) in axis.hours(where: every) {
            let x = axis.x(t)
            vLine(x: x, top: top, bottom: bottom, color: hr == 0 ? Palette.divider : Palette.grid)
            draw(Text(hourTickLabel(t, hr)).font(.system(size: 11)).foregroundStyle(Palette.secondary),
                 at: CGPoint(x: x, y: labelY), anchor: .top)
        }
    }
}

/// Card with a small-caps header row.
struct Card<Header: View, Content: View>: View {
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct SectionLabel: View {
    let text: String
    var color: Color = Palette.secondary
    init(_ text: String, color: Color = Palette.secondary) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(color)
    }
}

/// Turns off UIKit's scroll-to-top for the enclosing UIScrollView. Re-tapping the selected tab
/// (or tapping the status bar) would otherwise jump our invisible time-scrolling views to the
/// start of the data. Place it inside the ScrollView's content.
struct DisableScrollToTop: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Finder() }
    func updateUIView(_ uiView: UIView, context: Context) {}

    final class Finder: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            var v = superview
            while let view = v {
                if let scroll = view as? UIScrollView { scroll.scrollsToTop = false; return }
                v = view.superview
            }
        }
    }
}

/// Time travel takes over the screen: the tab bar (whose readouts are for now) hides, and a
/// "Back to now" button fades in exactly where it was. The bottom space is always reserved, so
/// showing or hiding the tab bar never resizes the view.
struct BackToNowBar: ViewModifier {
    let traveling: Bool
    let action: () -> Void
    /// Tab bar + home indicator, measured while the tab bar shows. Shared across tabs, so a tab
    /// first opened mid–time travel (tab bar already hidden) still reserves the right space.
    /// Every screen uses the one shared measurement, so their charts sit at the same height.
    /// (Each screen kept its own copy, and the inset reads a point or so differently depending on
    /// when a screen first appears, which moved one tab's chart down by a point.)
    @AppStorage("tabBarInset") private var storedInset: Double = 90
    private var reservedBottom: CGFloat { CGFloat(storedInset) }
    @MainActor static var measured: CGFloat {
        get { let v = UserDefaults.standard.double(forKey: "tabBarInset"); return v > 0 ? v : 90 }
        set { UserDefaults.standard.set(Double(newValue), forKey: "tabBarInset") }
    }

    func body(content: Content) -> some View {
        content
            .padding(.bottom, reservedBottom)
            .ignoresSafeArea(.container, edges: .bottom)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { measure(g.safeAreaInsets.bottom) }
                    .onChange(of: g.safeAreaInsets.bottom) { _, v in measure(v) }
            })
            .overlay(alignment: .bottom) {
                // Only in the view while traveling, so VoiceOver and UI tests see it only then.
                if traveling {
                    Button(action: action) {
                        Label("Back to now", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .accessibilityIdentifier("backToNow")
                    .foregroundStyle(Palette.primary)
                    .frame(maxWidth: .infinity)
                    // Centered where the floating tab bar sits, above the home indicator.
                    .padding(.bottom, max(0, reservedBottom - 50))
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(.opacity)
                }
            }
            .toolbar(traveling ? .hidden : .visible, for: .tabBar)
            .animation(.easeInOut(duration: 0.25), value: traveling)
    }
}

extension BackToNowBar {
    private func measure(_ inset: CGFloat) {
        // Only trust the inset while the tab bar is showing (it's much smaller when hidden).
        guard !traveling, inset > 40 else { return }
        // Whole points, and only the largest seen: the inset is a little smaller during the tab
        // bar's animations.
        let v = Double(inset.rounded())
        if v > storedInset || storedInset == 90 { storedInset = v }
    }
}

extension View {
    func backToNowBar(traveling: Bool, action: @escaping () -> Void) -> some View {
        modifier(BackToNowBar(traveling: traveling, action: action))
    }
}


/// Labels with a dark ring, rendered once and reused (see `GraphicsContext.haloText`).
@MainActor enum HaloTextCache {
    private static var images: [String: UIImage] = [:]
    /// The ring's reach: the image is this much bigger than the text on every side, so a label lands
    /// where it did when the text itself was drawn at the point.
    static let pad: CGFloat = 1.2

    static func image(_ s: String, color: Color, size: CGFloat, weight: Font.Weight) -> UIImage {
        let key = "\(s)|\(size)|\(weight)|\(color.description)"
        if let cached = images[key] { return cached }
        let uiWeight: UIFont.Weight = switch weight {
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        default: .regular
        }
        let font = UIFont.systemFont(ofSize: size, weight: uiWeight)
        let text = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: UIColor(color)])
        let dark = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: UIColor.black.withAlphaComponent(0.75)])
        let textSize = text.size()
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: ceil(textSize.width) + 2 * pad, height: ceil(textSize.height) + 2 * pad),
                                          format: format).image { _ in
            for (dx, dy) in [(-pad, -pad), (pad, pad), (-pad, pad), (pad, -pad)] {
                dark.draw(at: CGPoint(x: pad + dx, y: pad + dy))
            }
            text.draw(at: CGPoint(x: pad, y: pad))
        }
        // Labels change with the data (times, speeds), so keep the cache from growing without bound.
        if images.count > 500 { images.removeAll() }
        images[key] = img
        return img
    }
}
