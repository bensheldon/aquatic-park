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

    /// Momentum after a flick, like a UIScrollView: the time keeps moving and decays exponentially.
    struct Glide: Equatable {
        var start: Date
        var from: Date
        /// Chart seconds per real second at release.
        var velocity: Double
        /// iOS's normal deceleration rate (0.998 per ms) as an exponential decay constant;
        /// jumps (double tap) use a faster one.
        var decay = 2.0

        func time(at now: Date) -> Date {
            let dt = max(0, now.timeIntervalSince(start))
            return from.addingTimeInterval(velocity * (1 - exp(-decay * dt)) / decay)
        }
        /// When the glide has slowed to under a minute of chart time per second.
        var duration: Double { max(0, log(abs(velocity) / 60) / decay) }
    }
    @State private var glide: Glide?

    @State private var lockedHeight: CGFloat?

    /// Showing a time other than now (the user has dragged, flicked or double-tapped away).
    private var traveling: Bool { !followsNow }
    /// Where a double tap jumped from, so the next double tap can go back. Cleared by dragging.
    @State private var returnTo: Date?

    var body: some View {
        // Redraws every display frame only while gliding.
        TimelineView(.animation(paused: glide == nil)) { tl in
            let time = displayed(at: tl.date)
            content(time: time)
                // Tick each hour crossed while dragging or gliding; quiet during double-tap jumps.
                .sensoryFeedback(.selection, trigger: glide?.decay == 2 || glide == nil ? Int(time.timeIntervalSince1970 / 3600) : -1)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Current & Tide")
        .navigationBarTitleDisplayMode(.inline)
        // Keep the charts' size fixed while the tab bar slides away, so nothing jumps under the finger.
        .frame(height: traveling ? lockedHeight : nil, alignment: .top)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { lockedHeight = g.size.height }
                .onChange(of: g.size.height) { _, h in if !traveling { lockedHeight = h } }
        })
        .frame(maxHeight: .infinity, alignment: .top)
        // Time travel takes over the screen: the tab bar's readouts are for now, so hide it
        // until we're back at now.
        .toolbar(traveling ? .hidden : .visible, for: .tabBar)
        .animation(.easeInOut(duration: 0.25), value: traveling)
        .overlay(alignment: .bottom) {
            if traveling {
                Button { jumpToNow() } label: {
                    Label("Back to now", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .foregroundStyle(.white)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { t in if followsNow && glide == nil { selected = t } }
        .onAppear { if followsNow { selected = Date() } }
    }

    private func displayed(at now: Date) -> Date {
        guard let glide else { return selected }
        return clamp(glide.time(at: now))
    }

    /// Double tap: jump to now; double tap again (without dragging in between) to go back.
    private func toggleNow() {
        if let back = returnTo {
            returnTo = nil
            followsNow = false
            animate(to: back)
        } else {
            jumpToNow()
        }
    }

    private func jumpToNow() {
        let here = displayed(at: Date())
        guard abs(here.timeIntervalSinceNow) > 60 else { return }
        returnTo = here
        followsNow = true
        animate(to: Date())
    }

    /// Glides to `target` with a quick ease-out, using the same frame-driven glide as a flick.
    private func animate(to target: Date) {
        let from = displayed(at: Date())
        let k = 6.0
        // A decaying glide covers velocity / k in total.
        let new = Glide(start: Date(), from: from, velocity: target.timeIntervalSince(from) * k, decay: k)
        glide = new
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(min(new.duration, 1.2)))
            if glide == new { selected = clamp(target); glide = nil }
        }
    }

    private func clamp(_ t: Date) -> Date { min(max(t, bounds.lowerBound), bounds.upperBound) }

    private func content(time: Date) -> some View {
        let half = Self.spanHours / 2 * 3600
        let window = time.addingTimeInterval(-half)...time.addingTimeInterval(half)
        return VStack(alignment: .leading, spacing: 12) {
            header(time)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { toggleNow() }
            GeometryReader { geo in
                CurrentChart(curve: store.current, events: store.currentEvents, marker: time,
                             range: window, maxKt: maxKt)
                    .contentShape(Rectangle())
                    // Dragging up moves forward in time, like scrolling a list.
                    .gesture(scrub(points: geo.size.height, axis: \.height))
                    .simultaneousGesture(TapGesture(count: 2).onEnded { toggleNow() })
            }
            .accessibilityLabel("Current chart. Drag up or down to change the time.")
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    SectionLabel("Tide · Pier 41")
                    Spacer()
                    if let ft = tideFeet(time) { Text(String(format: "%.1f ft", ft)).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.tideLabel) }
                }
                GeometryReader { geo in
                    TideChart(hilo: store.tideHiLo, curve: store.tide, marker: time, range: window)
                        .contentShape(Rectangle())
                        .gesture(scrub(points: geo.size.width, axis: \.width))
                        .simultaneousGesture(TapGesture(count: 2).onEnded { toggleNow() })
                }
                .frame(height: 160)
                .accessibilityLabel("Tide chart. Drag left or right to change the time.")
            }
        }
    }

    private func header(_ selected: Date) -> some View {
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

    /// Fixed knot scale over all loaded data, so the chart doesn't rescale while scrubbing.
    private var maxKt: Int { max(1, Int(ceil(store.current.map { abs($0.v) }.max() ?? 0))) }

    private func tideFeet(_ selected: Date) -> Double? {
        guard let first = store.tide.first, let last = store.tide.last, selected >= first.t, selected <= last.t else { return nil }
        return Parsers.interp(store.tide, at: selected)
    }

    /// Where scrubbing may go: the loaded current data.
    private var bounds: ClosedRange<Date> {
        guard let a = store.current.first?.t, let b = store.current.last?.t, a < b else { return Date()...Date() }
        return a...b
    }

    private func scrub(points: CGFloat, axis: KeyPath<CGSize, CGFloat>) -> some Gesture {
        let secondsPerPoint = Self.spanHours * 3600 / Double(max(points, 1))
        return DragGesture(minimumDistance: 0)
            .onChanged { g in
                if dragStart == nil {
                    // Catch a gliding chart where it is, like touching a scrolling list.
                    let now = displayed(at: Date())
                    glide = nil
                    returnTo = nil
                    dragStart = now
                    selected = now
                    followsNow = false
                }
                let seconds = -Double(g.translation[keyPath: axis]) * secondsPerPoint
                selected = clamp(dragStart!.addingTimeInterval(seconds))
            }
            .onEnded { g in
                dragStart = nil
                let velocity = -Double(g.velocity[keyPath: axis]) * secondsPerPoint
                guard abs(velocity) > 600 else { return } // a slow release just stops
                let new = Glide(start: Date(), from: selected, velocity: velocity)
                glide = new
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(new.duration))
                    if glide == new { selected = clamp(new.time(at: Date())); glide = nil }
                }
            }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEEE, MMM d"; return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "h:mm a"; return f
    }()
}
