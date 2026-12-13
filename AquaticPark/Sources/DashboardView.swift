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
        TabView(selection: $tab) {
            NavigationStack { CurrentDetailView(store: store) }
                .tabItem { Label("Current", systemImage: "water.waves") }
                .tag(Tab.current)
            page("Water", tab: .water) { now in
                WaterCard(tempF: store.waterTempF, tempWhere: store.waterTempWhere, cityStatus: store.cityStatus,
                          city: store.citySample, surfrider: store.surfrider)
            }
            .tabItem { Label("Water", systemImage: "thermometer.medium") }
            page("Weather", tab: .weather) { now in
                WeatherCard(hours: store.hours, tempF: store.tempF, rainPct: store.rainPct, now: now)
            }
            .tabItem { Label("Weather", systemImage: "cloud.sun") }
            page("SERC Webcam", tab: .video) { _ in
                WebcamView(streamID: store.streamID)
            }
            .tabItem { Label("Video", systemImage: "video") }
        }
        .tint(Palette.flood)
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
