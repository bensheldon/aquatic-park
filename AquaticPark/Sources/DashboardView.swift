import SwiftUI

@main
struct AquaticParkApp: App {
    @State private var store = DashboardStore()
    var body: some Scene {
        WindowGroup {
            DashboardView(store: store).preferredColorScheme(.dark)
        }
    }
}

/// The tabs at the bottom of the screen.
enum Tab: Hashable { case current, water, weather, video }

struct DashboardView: View {
    let store: DashboardStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = Tab.current

    var body: some View {
        // Redrawn every minute so the tab previews stay current.
        TimelineView(.periodic(from: .now, by: 60)) { tl in tabs(now: tl.date) }
        // Hourly refresh while the app is on screen.
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, let at = store.fetchedAt, Date().timeIntervalSince(at) > 3600 {
                Task { await store.refresh() }
            }
        }
    }

    private func tabs(now: Date) -> some View {
        let preview = TabPreview(store: store, now: now)
        return TabView(selection: $tab) {
            NavigationStack { CurrentDetailView(store: store) }
                .tabItem { Label(preview.current, systemImage: "water.waves") }
                .tag(Tab.current)
            page("Water", tab: .water) { now in
                WaterCard(tempF: store.waterTempF, tempWhere: store.waterTempWhere, cityStatus: store.cityStatus,
                          city: store.citySample, surfrider: store.surfrider)
            }
            .tabItem { Label(preview.water, systemImage: "thermometer.medium") }
            page("Weather", tab: .weather) { now in
                WeatherCard(hours: store.hours, tempF: store.tempF, rainPct: store.rainPct, now: now)
            }
            .tabItem { Label(preview.weather, systemImage: preview.weatherSymbol) }
            page("SERC Webcam", tab: .video) { _ in
                WebcamView(streamID: store.streamID)
            }
            .tabItem { Label("Video", systemImage: "video") }
        }
        .tint(Palette.flood)
    }

    /// A scrolling tab with pull-to-refresh, redrawn every minute so "now" stays current.
    private func page<Content: View>(_ title: String, tab: Tab, @ViewBuilder content: @escaping (Date) -> Content) -> some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { tl in
                ScrollView {
                    VStack(spacing: 14) {
                        content(tl.date)
                        footer
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
                .refreshable { await store.refresh() }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
        }
        .tag(tab)
    }

    private var footer: some View {
        VStack(spacing: 4) {
            if !store.failed.isEmpty {
                Text("No data: " + store.failed.joined(separator: " ")).foregroundStyle(Palette.amber)
            }
            if let at = store.fetchedAt {
                Text("Updated \(at.formatted(date: .omitted, time: .shortened))")
            } else if store.isLoading {
                ProgressView().tint(.white)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.label)
        .frame(maxWidth: .infinity)
    }
}

/// Short live readouts for the tab bar labels, falling back to the tab name without data.
@MainActor struct TabPreview {
    let store: DashboardStore
    let now: Date

    /// "1.3 kt ebb"
    var current: String {
        guard !store.current.isEmpty else { return "Current" }
        let v = Parsers.interp(store.current, at: now)
        if abs(v) < 0.2 { return "Slack" }
        return String(format: "%.1f kt %@", abs(v), v >= 0 ? "flood" : "ebb")
    }

    /// "54° water"
    var water: String {
        store.waterTempF.map { "\(Int($0.rounded()))° water" } ?? "Water"
    }

    /// "58° · 12 mph"
    var weather: String {
        guard let h = hour else { return "Weather" }
        let mph = h.wind.split(separator: " ").last.map(String.init) ?? ""
        return mph.isEmpty ? "\(h.temp)°" : "\(h.temp)° · \(mph) mph"
    }

    var weatherSymbol: String { hour.map { symbol(for: $0.sky, at: $0.t) } ?? "cloud.sun" }

    private var hour: HourForecast? { store.hours.last(where: { $0.t <= now }) ?? store.hours.first }
}
