import MapKit
import SwiftUI

/// Prototype: every NOAA current station in SF Bay on a map. Arrows point where the water is
/// going (blue flood, green ebb), sized by speed; PORTS real-time meters are ringed and marked LIVE.
struct BayMapView: View {
    /// The main store: its Pier 35 current curve draws the time strip.
    let dash: DashboardStore
    /// Shared with the other tabs, so scrubbing here and there stays in sync.
    let scrub: Scrub
    @State private var store = BayCurrentsStore()
    @State private var stripScroll = ScrollPosition()
    @State private var stripPPH: CGFloat = 0
    @State private var scrolling = false

    private var now: Date { scrub.time }
    private var traveling: Bool { abs(scrub.time.timeIntervalSinceNow) > 120 }
    @State private var camera: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.80, longitude: -122.40),
        span: UserDefaults.standard.bool(forKey: "bayZoom")
            ? MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            : MKCoordinateSpan(latitudeDelta: 0.42, longitudeDelta: 0.42)))

    private var readings: [(BayStation, BayCurrent)] {
        // Live meters only know "now"; while time traveling, show predictions only.
        store.stations.compactMap { s in
            if s.live && traveling { return nil }
            return store.current(for: s, at: now).map { (s, $0) }
        }
    }

    var body: some View {
        NavigationStack {
            Map(position: $camera) {
                ForEach(readings, id: \.0.id) { s, c in
                    Annotation(s.name, coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon), anchor: .center) {
                        CurrentArrow(current: c, live: s.live)
                    }
                    .annotationTitles(.hidden)
                }
                // Aquatic Park
                Marker("Aquatic Park", systemImage: "figure.open.water.swim", coordinate: CLLocationCoordinate2D(latitude: 37.8065, longitude: -122.4233))
                    .tint(Palette.travel)
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .overlay(alignment: .top) { legend.padding(.top, 8) }
            .safeAreaInset(edge: .bottom, spacing: 0) { timeStrip }
            .overlay { if store.isLoading && store.predictions.isEmpty { ProgressView("Loading \(store.stations.count) stations…").tint(.white) } }
            .navigationTitle("Bay Currents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
        }
        .task { await store.load() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { t in
            if !traveling && !scrolling { scrollStrip(to: t) }
        }
    }

    // MARK: - Time strip: Pier 35's current over a day; slide it to move the whole map in time.

    private var bounds: ClosedRange<Date> {
        guard let a = dash.current.first?.t, let b = dash.current.last?.t, a < b else { return Date()...Date() }
        return a...b
    }

    private var timeStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Self.timeFormatter.string(from: now))
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(traveling ? Palette.travel : Palette.big)
                Spacer()
                if traveling {
                    Button("Now") { scrollStrip(to: Date()) }
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(.white)
                } else {
                    SectionLabel("Current · Pier 35")
                }
            }
            GeometryReader { geo in
                let pph = geo.size.width / 24
                ZStack {
                    CurrentStripChart(curve: dash.current, marker: now,
                                      range: now.addingTimeInterval(-12 * 3600)...now.addingTimeInterval(12 * 3600),
                                      markerColor: traveling ? Palette.travel : .white)
                        .allowsHitTesting(false)
                    ScrollView(.horizontal) {
                        Color.clear.contentShape(Rectangle())
                            .frame(width: CGFloat(bounds.upperBound.timeIntervalSince(bounds.lowerBound) / 3600) * pph + geo.size.width,
                                   height: geo.size.height)
                            .onTapGesture(count: 2) { scrollStrip(to: Date()) }
                    }
                    .scrollIndicators(.hidden)
                    .scrollPosition($stripScroll)
                    .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                        guard scrolling, pph > 0 else { return }
                        scrub.time = bounds.lowerBound.addingTimeInterval(Double(x / pph) * 3600)
                    }
                    .onScrollPhaseChange { _, phase in scrolling = phase == .interacting || phase == .decelerating }
                }
                .onAppear { stripPPH = pph; scrollStrip(to: now) }
                .onChange(of: pph) { stripPPH = pph; scrollStrip(to: now) }
                .onChange(of: dash.current.first?.t) { scrollStrip(to: now) }
            }
            .frame(height: 64)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .background(Color.black)
        .sensoryFeedback(.selection, trigger: Int(now.timeIntervalSince1970 / 3600))
    }

    private func scrollStrip(to t: Date) {
        scrolling = false
        // Before the current data loads there's nothing to clamp to; keep the time as is.
        guard !dash.current.isEmpty, stripPPH > 0 else { return }
        let clamped = min(max(t, bounds.lowerBound), bounds.upperBound)
        scrub.time = clamped
        stripScroll.scrollTo(x: CGFloat(clamped.timeIntervalSince(bounds.lowerBound) / 3600) * stripPPH)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEE h:mm a"; return f
    }()

    private var legend: some View {
        HStack(spacing: 14) {
            Label("Flood", systemImage: "arrow.up").foregroundStyle(Palette.flood)
            Label("Ebb", systemImage: "arrow.up").foregroundStyle(Palette.ebb)
            HStack(spacing: 4) { Circle().stroke(.white, lineWidth: 2).frame(width: 12, height: 12); Text("Live meter") }
            Text("\(readings.count) stations").foregroundStyle(Palette.label)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.bottom, 8)
    }
}

/// An arrow pointing where the water flows, length by speed, with the speed under it.
struct CurrentArrow: View {
    let current: BayCurrent
    let live: Bool

    var body: some View {
        let color = live ? Color.white : (current.flood ? Palette.flood : Palette.ebb)
        let length = 14 + min(current.knots, 4) * 9
        VStack(spacing: 1) {
            ZStack {
                if live { Circle().stroke(Color.white, lineWidth: 2).frame(width: 34, height: 34) }
                Image(systemName: "arrow.up")
                    .resizable().scaledToFit()
                    .frame(width: length * 0.55, height: length)
                    .fontWeight(.heavy)
                    .foregroundStyle(color)
                    .rotationEffect(.degrees(current.toward))
                    .shadow(color: .black.opacity(0.7), radius: 1.5)
            }
            // Speeds only on live meters; predicted arrows say it with their length.
            if live {
                Text(String(format: "%.1f kt", current.knots))
                    .font(.system(size: 10, weight: .bold)).monospacedDigit()
                    .foregroundStyle(color)
                    .shadow(color: .black, radius: 2)
            }
        }
        .opacity(current.knots < 0.15 ? 0.5 : 1)
    }
}

/// Pier 35's current as a horizontal strip: flood above the slack line (blue), ebb below (green).
struct CurrentStripChart: View {
    let curve: [Point]
    let marker: Date
    let range: ClosedRange<Date>
    var markerColor: Color = .white

    var body: some View { Canvas { ctx, size in draw(ctx, size) } }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let top: CGFloat = 2, bottom = size.height - 16, mid = (top + bottom) / 2
        let axis = TimeAxis(range: range, left: 0, right: size.width)
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 2) { $0 % 6 == 0 }
        let peak = max(1, curve.map { abs($0.v) }.max() ?? 1)
        func y(_ v: Double) -> CGFloat { mid - (bottom - top) / 2 * CGFloat(v / peak) }
        let pts = curve.filter { axis.contains($0.t) }
        guard let first = pts.first, let last = pts.last else { return }
        for (sign, color) in [(1.0, Palette.flood), (-1.0, Palette.ebb)] {
            var area = Path(); area.move(to: CGPoint(x: axis.x(first.t), y: mid))
            var line = Path(), started = false
            for p in pts {
                let v = sign > 0 ? max(p.v, 0) : min(p.v, 0)
                let pt = CGPoint(x: axis.x(p.t), y: y(v))
                area.addLine(to: pt)
                if v != 0 { if started { line.addLine(to: pt) } else { line.move(to: pt); started = true } } else { started = false }
            }
            area.addLine(to: CGPoint(x: axis.x(last.t), y: mid)); area.closeSubpath()
            ctx.fill(area, with: .color(color.opacity(0.25)))
            ctx.stroke(line, with: .color(color), lineWidth: 2)
        }
        ctx.hLine(y: mid, left: 0, right: size.width, color: .white.opacity(0.35))
        let traveling = markerColor != .white
        if traveling { ctx.nowLine(x: axis.x(Date()), top: top, bottom: bottom) }
        ctx.marker(from: CGPoint(x: axis.x(marker), y: top), to: CGPoint(x: axis.x(marker), y: bottom), traveling: traveling)
    }
}
