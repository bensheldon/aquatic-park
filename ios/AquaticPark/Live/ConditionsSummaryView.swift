import SwiftUI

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
    @Environment(\.screenLayout) private var layout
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

    @ViewBuilder private var card: some View {
        if layout.isWide {
            // Fills its box with the largest text that fits, and scrolls if none does.
            ViewThatFits(in: .vertical) {
                ForEach([28, 26, 24, 22, 20, 18, 17, 16, 15], id: \.self) { text(size: $0) }
                ScrollView { text(size: 15) }.scrollIndicators(.hidden)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .clipShape(BoxStyle.shape())
            .box()
        } else {
            text(size: 15).box()
        }
    }

    private func text(size: CGFloat) -> some View {
        let time = picked ?? now
        let traveling = Scrub.isTraveling(time, now: now)
        var inputs = inputs
        inputs.ahead = Scrub.isAhead(time, now: now)
        inputs.now = now
        let summary = ConditionsSummary(inputs, at: time)
        let spacing = (size * 2 / 3).rounded()
        return VStack(alignment: .leading, spacing: spacing) {
            // The time on top, away from a thumb on the dial at the bottom of the screen.
            HStack {
                // The time in white (amber during time travel), the day in gray.
                (Text(Self.timeFormatter.string(from: time)).foregroundStyle(traveling ? Palette.travel : Palette.primary)
                 + Text(" · " + Self.dayFormatter.string(from: time)).foregroundStyle(Palette.secondary))
                    .font(.system(size: min(size, 17), weight: .semibold)).monospacedDigit()
                Spacer()
                unitToggle
            }
            if summary.paragraphs.isEmpty {
                Text("Waiting for data").foregroundStyle(Palette.secondary)
            }
            paragraphs(summary, size: size, spacing: spacing)
        }
        .font(.system(size: size))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(BoxStyle.padding)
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

    private func paragraphs(_ summary: ConditionsSummary, size: CGFloat, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(summary.paragraphs, id: \.self) { p in
                Text(SummaryStyle.styled(p, caution: summary.caution, size: size)).fixedSize(horizontal: false, vertical: true)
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
