import SwiftUI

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
struct DisableScrollToTop: View {
    var body: some View { ScrollViewFinder { $0.scrollsToTop = false } }
}

/// Stops a chart that's still coasting after a flick, so that going back to now lands on now and
/// stays there. SwiftUI can move a scroll view, but has no way to end its momentum.
/// Place `finder` inside the ScrollView's content.
@MainActor final class ScrollStopper {
    private weak var scrollView: UIScrollView?
    var finder: some View { ScrollViewFinder { [weak self] in self?.scrollView = $0 } }

    func stop() {
        guard let scrollView else { return }
        // Lets go of a finger that's still dragging.
        scrollView.panGestureRecognizer.isEnabled = false
        scrollView.panGestureRecognizer.isEnabled = true
        // Moving it to where it already is ends the momentum.
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
    }
}

/// Finds the UIScrollView around it.
private struct ScrollViewFinder: UIViewRepresentable {
    let found: (UIScrollView) -> Void
    func makeUIView(context: Context) -> Finder { Finder(found) }
    func updateUIView(_ uiView: Finder, context: Context) {}

    final class Finder: UIView {
        private let found: (UIScrollView) -> Void
        init(_ found: @escaping (UIScrollView) -> Void) { self.found = found; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var v = superview
            while let view = v {
                if let scroll = view as? UIScrollView { found(scroll); return }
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
    /// The time on screen, which decides where the icon points.
    let time: Date
    let action: () -> Void
    /// Tab bar + home indicator, measured while the tab bar shows. Shared across tabs, so a tab
    /// first opened mid–time travel (tab bar already hidden) still reserves the right space.
    /// Every screen uses the one shared measurement, so their charts sit at the same height.
    /// (Each screen kept its own copy, and the inset reads a point or so differently depending on
    /// when a screen first appears, which moved one tab's chart down by a point.)
    @AppStorage("tabBarInset") private var storedInset: Double = 90
    /// This screen's insets now, which say whether the tab bar is at the side (see `TabBarRoom`).
    @State private var insets = EdgeInsets()
    private var atSide: Bool { atSide(insets) }
    private var reservedBottom: CGFloat { TabBarRoom.bottom(inset: insets.bottom, atSide: atSide, saved: storedInset) }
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
                    .onAppear { measure(g.safeAreaInsets) }
                    .onChange(of: g.safeAreaInsets) { _, v in measure(v) }
            })
            .overlay(alignment: atSide ? (insets.trailing > insets.leading ? .bottomTrailing : .bottomLeading) : .bottom) {
                // Only in the view while traveling, so VoiceOver and UI tests see it only then.
                if traveling {
                    if atSide { sideButton } else { bottomButton }
                }
            }
            .toolbar(traveling ? .hidden : .visible, for: .tabBar)
            .animation(.easeInOut(duration: 0.25), value: traveling)
    }
}

extension BackToNowBar {
    private var symbol: String { BackToNow.symbol(showing: time, now: AppClock.now()) }

    private var bottomButton: some View {
        Button(action: action) {
            Label("Back to now", systemImage: symbol)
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

    /// In the side column, where the tab bar was, so it doesn't cover the charts.
    private var sideButton: some View {
        let width: CGFloat = 68
        return Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).accessibilityHidden(true)
                Text("Back to now").font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
            }
            .padding(.vertical, 12)
            .frame(width: width)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .accessibilityIdentifier("backToNow")
        .foregroundStyle(Palette.primary)
        .padding(.bottom, 25)
        // Out of the content and into the column beside it.
        .offset(x: insets.trailing > insets.leading ? width : -width)
        .transition(.opacity)
    }

    private func measure(_ new: EdgeInsets) {
        insets = new
        if let v = TabBarRoom.toSave(inset: new.bottom, atSide: atSide(new), traveling: traveling, saved: storedInset) { storedInset = v }
    }

    private func atSide(_ i: EdgeInsets) -> Bool { TabBarRoom.isAtSide(leading: i.leading, trailing: i.trailing) }
}

extension View {
    func backToNowBar(traveling: Bool, time: Date, action: @escaping () -> Void) -> some View {
        modifier(BackToNowBar(traveling: traveling, time: time, action: action))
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
        let dark = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: BoxStyle.uiColor.withAlphaComponent(0.75)])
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
