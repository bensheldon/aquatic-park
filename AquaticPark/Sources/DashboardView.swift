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

struct DashboardView: View {
    let store: DashboardStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            // Redraw every minute so the now line and "current" values slide.
            TimelineView(.periodic(from: .now, by: 60)) { tl in
                ScrollView {
                    content(now: tl.date).padding(.horizontal, 16).padding(.bottom, 24)
                }
                .refreshable { await store.refresh() }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Aquatic Park")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
        }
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

    @ViewBuilder
    private func content(now: Date) -> some View {
        let tide = TideCard(hilo: store.tideHiLo, curve: store.tide, now: now)
        let current = CurrentCard(curve: store.current, events: store.currentEvents, now: now)
        let weather = WeatherCard(hours: store.hours, tempF: store.tempF, rainPct: store.rainPct, now: now)
        let water = WaterCard(tempF: store.waterTempF, tempWhere: store.waterTempWhere, cityStatus: store.cityStatus,
                              city: store.citySample, surfrider: store.surfrider)
        VStack(spacing: 14) {
            if sizeClass == .regular {
                // Like the photo frame: the vertical current chart runs down a sidebar.
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 14) { WebcamView(streamID: store.streamID); tide; weather }
                        .frame(maxWidth: .infinity)
                    VStack(spacing: 14) { water; current.chartHeight(620) }
                        .frame(width: 340)
                }
            } else {
                WebcamView(streamID: store.streamID)
                water
                tide
                current
                weather
            }
            footer(now: now)
        }
    }

    private func footer(now: Date) -> some View {
        VStack(spacing: 4) {
            if !store.failed.isEmpty {
                Text("No data: " + store.failed.joined(separator: " ")).foregroundStyle(Palette.amber)
            }
            if let at = store.fetchedAt {
                Text("Updated \(at.formatted(date: .omitted, time: .shortened))")
            } else if store.isLoading {
                ProgressView().tint(.white)
            }
            Text("NOAA · NWS · SFPUC · Surfrider SF · SERC").foregroundStyle(Palette.faint)
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.label)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}
