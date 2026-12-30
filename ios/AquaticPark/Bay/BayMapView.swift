import MapKit
import SwiftUI

/// Prototype: every NOAA current station in SF Bay on a map. Arrows point where the water is
/// going (blue flood, green ebb), sized by speed; PORTS real-time meters are ringed and marked LIVE.
struct BayMapView: View {
    /// The main store: its current curve (southwest of Alcatraz) draws the time strip.
    let dash: DashboardStore
    /// Shared with the other tabs, so scrubbing here and there stays in sync.
    let scrub: Scrub
    @State private var store = BayCurrentsStore()
    @State private var stripScroll = ScrollPosition()
    @State private var stripPPH: CGFloat = 0
    @State private var stopper = ScrollStopper()
    @State private var scrolling = false
    /// The station whose details show above the dial (`-baySelect <id>` on launch, for screenshots).
    @State private var selectedID: String? = UserDefaults.standard.string(forKey: "baySelect")

    /// Local copy of the time (written through to the shared Scrub), so the other tabs don't redraw
    /// while the map scrubs.
    @State private var time = AppClock.now()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.screenLayout) private var layout
    private var now: Date { time }
    private var traveling: Bool { !scrub.followsNow && Scrub.isTraveling(time, now: AppClock.now()) }
    /// Arrows only change every 5 minutes of map time, so scrubbing doesn't rebuild ~130
    /// annotations on every frame.
    private var arrowTime: Date { Date(timeIntervalSince1970: (time.timeIntervalSince1970 / 300).rounded() * 300) }
    @State private var camera: MapCameraPosition = Self.home
    /// The whole bay, north up. Tapping the Bay tab again flies back here.
    static let home: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.80, longitude: -122.40),
        span: UserDefaults.standard.bool(forKey: "bayZoom")
            ? MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            // As wide as fits in the map's box at the scale that showed 0.42° across the whole screen.
            : MKCoordinateSpan(latitudeDelta: 0.42, longitudeDelta: 0.387)))

    private var readings: [(BayStation, BayCurrent)] {
        store.stations.compactMap { s in store.current(for: s, at: arrowTime).map { (s, $0) } }
    }

    var body: some View {
        NavigationStack {
            // A plain stack, not safeAreaInset: the map's own safe area never changes when the tab
            // bar hides or the station card appears, so MapKit doesn't shift the view.
            VStack(spacing: 0) {
                Map(position: $camera) {
                    ForEach(readings, id: \.0.id) { s, c in
                        Annotation(s.name, coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon), anchor: .center) {
                            CurrentArrow(current: c, live: s.live, selected: s.id == selectedID)
                                // A 44 pt tap target (Apple's minimum), whatever the arrow's size.
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                                .onTapGesture { selectedID = s.id == selectedID ? nil : s.id }
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { legend.padding(.top, 8) }
                .overlay(alignment: .bottomLeading) {
                    // Over a corner of a wide map, above Apple's name on it.
                    if layout.isWide, let s = selected { stationCard(s).frame(width: 340).padding(.leading, 12).padding(.bottom, 32) }
                }
                .overlay { if store.isLoading && store.predictions.isEmpty { ProgressView("Loading \(store.stations.count) stations…").tint(.white) } }
                .clipShape(BoxStyle.shape())
                .padding(.horizontal, BoxStyle.margin)
                if !layout.isWide, let s = selected {
                    stationCard(s)
                        .padding(.horizontal, BoxStyle.margin).padding(.top, BoxStyle.gap)
                        .background(Color.black)
                }
                timeStrip
            }
            .backToNowBar(traveling: traveling, time: time) { jumpToNow() }
            .navigationTitle("Bay currents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
            .titleHiddenUnderTabBar()
        }
        // Not .task: a view-scoped task gets cancelled when the tab bar rebuilds the view, which
        // left the map with stations but no predictions. This load runs to completion.
        .onAppear { if store.predictions.isEmpty { Task { await store.load() } } }
        // Check the bay data again whenever the other data refreshes: every hour, on returning
        // to the app after an hour, and when a tab is tapped again.
        .onChange(of: dash.updatedAt) { Task { await store.load() } }
        .onChange(of: scrub.reselect) {
            guard scrub.reselectedTab == .bay else { return }
            withAnimation(.smooth(duration: 0.5)) { camera = Self.home }
        }
        .onReceive(Timer.publish(every: AppClock.tick, on: .main, in: .common).autoconnect()) { _ in
            if !traveling && !scrolling { scrollStrip(to: AppClock.now()) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, scrub.followsNow, !scrolling { scrollStrip(to: AppClock.now()) }
        }
    }

    // MARK: - Selected station: follows the dial as you scrub.

    private var selected: BayStation? { store.stations.first { $0.id == selectedID } }

    private func stationCard(_ s: BayStation) -> some View {
        let c = store.current(for: s, at: now)
        let p = store.predictions[s.id]
        let color = c.map { s.live ? Color.white : ($0.flood ? Palette.flood : Palette.ebb) } ?? Palette.secondary
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(s.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.primary).lineLimit(1)
                Spacer()
                Button { selectedID = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.secondary) }
                    .accessibilityLabel("Close")
            }
            if let c {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%.1f kt", c.knots)).font(.system(size: 26, weight: .bold)).monospacedDigit().foregroundStyle(color)
                    Text(CurrentTilt.stationKind(knots: c.knots, flood: c.flood)).foregroundStyle(color)
                    Image(systemName: "arrow.up").fontWeight(.bold).foregroundStyle(color).rotationEffect(.degrees(c.toward))
                    Text("toward \(Self.compass(c.toward))").foregroundStyle(Palette.primary)
                    Spacer()
                }
                .font(.system(size: 15))
            } else {
                Text(s.live ? "Live readings only show at now" : "No prediction at this time").font(.system(size: 14)).foregroundStyle(Palette.secondary)
            }
            if let p {
                // The next two turns after the scrubbed time.
                HStack(spacing: 14) {
                    ForEach(p.events.filter { $0.t > now }.prefix(2), id: \.t) { e in
                        Text("\(e.type == "slack" ? "Slack" : "Max \(e.type) \(String(format: "%.1f kt", abs(e.v)))") \(Parsers.clock(e.t))")
                    }
                }
                .font(.system(size: 13)).foregroundStyle(Palette.primary)
            }
            Text(s.live ? "NOAA PORTS current meter \(s.id)" : "NOAA prediction station \(s.id)\(s.bin.map { ", bin \($0)" } ?? "")")
                .font(.system(size: 11)).foregroundStyle(Palette.secondary)
        }
        .padding(BoxStyle.padding)
        .box()
    }

    private static func compass(_ deg: Double) -> String {
        let pts = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        return pts[Int((deg.truncatingRemainder(dividingBy: 360) + 360 + 11.25) / 22.5) % 16]
    }

    // MARK: - Time strip: the current southwest of Alcatraz over a day; slide it to move the whole map in time.

    /// The dial covers 12 h back to 36 h ahead of when the map opened (the predictions' span).
    @State private var opened = AppClock.now()
    private var bounds: ClosedRange<Date> { opened.addingTimeInterval(-12 * 3600)...opened.addingTimeInterval(36 * 3600) }
    /// The same time scale as every chart in the app (CurrentDetailView.spanHours).
    private static let hoursOnScreen = CurrentDetailView.spanHours

    private var timeStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                // As on the Live tab: the time in white (amber during time travel), the day in gray.
                (Text(Self.timeFormatter.string(from: now)).foregroundStyle(traveling ? Palette.travel : Palette.primary)
                 + Text(" · " + Self.dayFormatter.string(from: now)).foregroundStyle(Palette.secondary))
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                Spacer()
            }
            .padding(.horizontal, BoxStyle.padding)
            GeometryReader { geo in
                // Whole points: SwiftUI can report sizes that differ by rounding errors between
                // layouts, and a change here moves the scroll view, which stops a fling.
                let pph = geo.size.width.rounded() / Self.hoursOnScreen
                let half = Self.hoursOnScreen / 2 * 3600
                ZStack {
                    TimeDial(marker: now, range: now.addingTimeInterval(-half)...now.addingTimeInterval(half),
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
                    .scrollPosition($stripScroll)
                    .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                        guard scrolling, pph > 0 else { return }
                        time = bounds.lowerBound.addingTimeInterval(Double(x / pph) * 3600)
                        scrub.select(time)
                    }
                    .onScrollPhaseChange { _, phase in scrolling = phase == .interacting || phase == .decelerating }
                }
                .onAppear { stripPPH = pph; scrollStrip(to: scrub.timeToShow) }
                .onChange(of: pph) { stripPPH = pph; scrollStrip(to: scrub.followsNow ? AppClock.now() : time) }
            }
            .frame(height: 52)
        }
        // The hours are under the box.
        .box(top: 7, bottom: -TimeDial.underBox, coversCorners: true)
        .padding(.horizontal, BoxStyle.margin).padding(.top, 7 + BoxStyle.gap).padding(.bottom, 8)
        .background(Color.black)
        .sensoryFeedback(.selection, trigger: Int(now.timeIntervalSince1970 / 3600))
    }

    private func jumpToNow() {
        scrolling = false
        stopper.stop()
        scrollStrip(to: AppClock.now())
    }

    private func scrollStrip(to t: Date) {
        scrolling = false
        guard stripPPH > 0 else { return }
        let clamped = min(max(t, bounds.lowerBound), bounds.upperBound)
        time = clamped
        scrub.select(clamped)
        stripScroll.scrollTo(x: CGFloat(clamped.timeIntervalSince(bounds.lowerBound) / 3600) * stripPPH)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "h:mm a"; return f
    }()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEEE, MMM d"; return f
    }()

    private var legend: some View {
        HStack(spacing: 14) {
            Label("Ebb", systemImage: "arrow.left").foregroundStyle(Palette.ebb)
            Label("Flood", systemImage: "arrow.right").foregroundStyle(Palette.flood)
            Text("\(readings.count) stations").foregroundStyle(Palette.secondary)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.bottom, 8)
    }
}
