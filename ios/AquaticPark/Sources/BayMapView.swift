import MapKit
import SwiftUI

/// Prototype: every NOAA current station in SF Bay on a map. Arrows point where the water is
/// going (blue flood, green ebb), sized by speed; PORTS real-time meters are ringed and marked LIVE.
struct BayMapView: View {
    @State private var store = BayCurrentsStore()
    @State private var now = Date()
    @State private var camera: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.80, longitude: -122.40),
        span: UserDefaults.standard.bool(forKey: "bayZoom")
            ? MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            : MKCoordinateSpan(latitudeDelta: 0.42, longitudeDelta: 0.42)))

    private var readings: [(BayStation, BayCurrent)] {
        store.stations.compactMap { s in store.current(for: s, at: now).map { (s, $0) } }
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
            .overlay(alignment: .bottom) { legend }
            .overlay { if store.isLoading && store.predictions.isEmpty { ProgressView("Loading \(store.stations.count) stations…").tint(.white) } }
            .navigationTitle("Bay Currents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
        }
        .task { await store.load() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
    }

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
