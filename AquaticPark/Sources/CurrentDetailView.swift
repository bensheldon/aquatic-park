import SwiftUI

/// Full-screen current + tide at a chosen time. Drag the current chart up/down or the tide chart
/// left/right to scrub; the time, both charts and the readouts move together.
struct CurrentDetailView: View {
    let store: DashboardStore
    @State private var selected = Date()
    /// `selected` when the active drag began.
    @State private var dragStart: Date?
    /// Until the user scrubs, the selected time follows the clock.
    @State private var followsNow = true

    /// Hours visible in each chart, centered on the selected time.
    static let spanHours = 24.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            GeometryReader { geo in
                CurrentChart(curve: store.current, events: store.currentEvents, marker: selected,
                             range: window, maxKt: maxKt)
                    .contentShape(Rectangle())
                    // Dragging up moves forward in time, like scrolling a list.
                    .gesture(scrub(points: geo.size.height, axis: \.height))
            }
            .accessibilityLabel("Current chart. Drag up or down to change the time.")
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    SectionLabel("Tide · Pier 41")
                    Spacer()
                    if let ft = tideFeet { Text(String(format: "%.1f ft", ft)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.tideLabel) }
                }
                GeometryReader { geo in
                    TideChart(hilo: store.tideHiLo, curve: store.tide, marker: selected, range: window)
                        .contentShape(Rectangle())
                        .gesture(scrub(points: geo.size.width, axis: \.width))
                }
                .frame(height: 160)
                .accessibilityLabel("Tide chart. Drag left or right to change the time.")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Current & Tide")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if abs(selected.timeIntervalSinceNow) > 300 {
                Button("Now") { withAnimation(.easeOut(duration: 0.25)) { selected = Date(); followsNow = true } }
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { t in if followsNow { selected = t } }
        .onAppear { if followsNow { selected = Date() } }
        .sensoryFeedback(.selection, trigger: Int(selected.timeIntervalSince1970 / 3600))
    }

    private var header: some View {
        let v = Parsers.interp(store.current, at: selected)
        let slack = abs(v) < 0.2
        let color = slack ? Color.white : v >= 0 ? Palette.flood : Palette.ebb
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Self.dayFormatter.string(from: selected))
                Spacer()
                SectionLabel("Current · Pier 35")
            }
            .font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.label)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Self.timeFormatter.string(from: selected)).font(.system(size: 34, weight: .bold)).monospacedDigit().foregroundStyle(Palette.big)
                Spacer()
                Text(String(format: "%.1f kt", abs(v))).font(.system(size: 28, weight: .bold)).monospacedDigit().foregroundStyle(color)
                Text(slack ? "Slack" : v >= 0 ? "Flood" : "Ebb").font(.system(size: 17)).foregroundStyle(color)
            }
        }
        .padding(.top, 4)
    }

    private var window: ClosedRange<Date> {
        let half = Self.spanHours / 2 * 3600
        return selected.addingTimeInterval(-half)...selected.addingTimeInterval(half)
    }

    /// Fixed knot scale over all loaded data, so the chart doesn't rescale while scrubbing.
    private var maxKt: Int { max(1, Int(ceil(store.current.map { abs($0.v) }.max() ?? 0))) }

    private var tideFeet: Double? {
        guard let first = store.tide.first, let last = store.tide.last, selected >= first.t, selected <= last.t else { return nil }
        return Parsers.interp(store.tide, at: selected)
    }

    /// Where scrubbing may go: the loaded current data.
    private var bounds: ClosedRange<Date> {
        guard let a = store.current.first?.t, let b = store.current.last?.t, a < b else { return Date()...Date() }
        return a...b
    }

    private func scrub(points: CGFloat, axis: KeyPath<CGSize, CGFloat>) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { g in
                let start = dragStart ?? selected
                if dragStart == nil { dragStart = start; followsNow = false }
                let seconds = -Double(g.translation[keyPath: axis] / max(points, 1)) * Self.spanHours * 3600
                selected = min(max(start.addingTimeInterval(seconds), bounds.lowerBound), bounds.upperBound)
            }
            .onEnded { _ in dragStart = nil }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEEE, MMM d"; return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "h:mm a"; return f
    }()
}
