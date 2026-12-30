import SwiftUI
import WidgetKit

struct DashboardView: View {
    /// Redraws when the °F/°C toggle changes.
    @AppStorage(Temperature.key) private var temperatureUnit = ""
    let store: DashboardStore
    let schedules: ScheduleStore
    /// The unsaved schedule edits it starts with, for screenshots.
    var drafts = ScheduleDrafts()
    @Environment(\.scenePhase) private var scenePhase
    /// The app opens on the Live tab. `-startTab current|water|weather|bay` on launch picks another (for tests and screenshots).
    @State private var tab: Tab = {
        switch UserDefaults.standard.string(forKey: "startTab") {
        case "current": .current
        case "water": .water
        case "weather": .water
        case "bay": .bay
        case "schedule", "swims": .schedule
        default: .live
        }
    }()
    /// Ticks every minute so the tab previews stay current. A plain timer, not a TimelineView
    /// around the TabView: that combination spun the main thread when switching tabs.
    @State private var now = AppClock.now()
    /// Shared scrub time: the Current, Water and Weather tabs are the same screen with a
    /// different panel under the current, so the tab bar picks the panel.
    @State private var scrub = Scrub()
    @State private var layout = ScreenLayout.phone
    @State private var topTabBarFitsWind = true
    @Environment(\.horizontalSizeClass) private var widthClass
    /// The room for the Live tab's boxes, and where a fold crosses it.
    @State private var liveRoom = LiveRoom()
    private struct LiveRoom: Equatable { var height: CGFloat = 0; var fold: ClosedRange<CGFloat>? }

    var body: some View {
        tabs(now: now)
        .environment(\.screenLayout, layout)
        .environment(\.tabBarAtTop, tabBarAtTop)
        .onGeometryChange(for: ScreenLayout.self) { g in
            ScreenLayout(window: CGSize(width: g.size.width, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom))
        } action: { layout = $0 }
        .onGeometryChange(for: Bool.self) { ScreenLayout.topTabBarFitsWind(width: $0.size.width) } action: { topTabBarFitsWind = $0 }
        .onReceive(Timer.publish(every: AppClock.tick, on: .main, in: .common).autoconnect()) { _ in now = AppClock.now() }
        // Hourly refresh while the app is on screen, or in a minute after a check that failed.
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(Refresh.next(offline: store.offline)))
            }
        }
        // The widgets link to aquaticpark://current.
        .onOpenURL { url in
            if url.host == "current" { tab = .current }
            // Build 33's Live Activities link to aquaticpark://swims.
            if url.host == "schedule" || url.host == "swims" { tab = .schedule }
        }
        // The widgets can't read the app's own settings, so the °F/°C choice is copied to the App Group.
        .onChange(of: temperatureUnit, initial: true) { _, unit in
            if AppGroup.defaults.string(forKey: Temperature.key) ?? "" != unit {
                AppGroup.defaults.set(unit, forKey: Temperature.key)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            schedules.refresh()
            Task {
                // Even without new data, a swim's Live Activity may be due to end.
                await ScheduleActivities.sync(feeds: store.feeds)
                if Refresh.onActive(now: Date(), updatedAt: store.updatedAt, offline: store.offline) { await store.refresh() }
            }
        }
        // Here as well as in the Schedule tab, which may not have been opened when a change comes from
        // another device.
        .onChange(of: schedules.sessions) { Task { await ScheduleActivities.sync(feeds: store.feeds) } }
        .onChange(of: now) { before, now in
            if SchedulePlanner.changes(sessions: schedules.sessions, from: before, to: now, log: .load()) {
                Task { await ScheduleActivities.sync(feeds: store.feeds) }
            }
        }
    }

    private var tabBarAtTop: Bool { UIDevice.current.userInterfaceIdiom == .pad && widthClass == .regular }

    private func tabs(now: Date) -> some View {
        // The unit is passed in, so changing it redraws the tab bar labels.
        let preview = TabPreview(store: store, now: now, fahrenheit: Temperature.fahrenheit(saved: temperatureUnit),
                                 showsWind: !tabBarAtTop || topTabBarFitsWind)
        // Tapping the tab that's already selected. iOS would scroll its scroll view to the top,
        // which would put the charts out of step. Instead it refreshes and goes back to now.
        let selection = Binding<Tab>(get: { tab }, set: { new in
            if new == tab {
                // Tapping the selected tab again checks for new data, with a light tap to say so,
                reloadTaps += 1
                Task { await store.refreshForUser() }
                // and goes back to now.
                if new != .live { scrub.reselectedTab = new; scrub.reselect += 1 }
            }
            tab = new
        })
        return TabView(selection: selection) {
            Group {
            // The same Back to now bar as the other tabs, in place of the tab bar, while the summary is away from now.
            page("Live", tab: .live, picked: livePicked, backToNow: { liveBackToNow += 1 },
                 bottom: { date in AnyView(ConditionsSummaryView(store: store, now: date, part: .dial, picked: $livePicked, backToNow: liveBackToNow)) }) { date in
                WebcamView(streamID: store.streamID)
                ConditionsSummaryView(store: store, now: date, picked: $livePicked)
            }
            .tabItem {
                // A smaller camera than the default tab icon size, to sit with the custom icons.
                Label { Text(title(.live, "Live")) } icon: {
                    icon(.live, Image(uiImage: UIImage(systemName: "video", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .regular))!
                        .withRenderingMode(.alwaysTemplate)))
                }
            }
            CurrentDetailView(store: store, scrub: scrub, panel: .tide, isShown: tab == .current)
                .tabItem { Label { Text(title(.current, preview.current)) } icon: { icon(.current, Image(uiImage: preview.currentIcon(selected: tab == .current))) } }
                .tag(Tab.current)
            CurrentDetailView(store: store, scrub: scrub, panel: .conditions, isShown: tab == .water)
            .tag(Tab.water)
            .tabItem { Label { Text(title(.water, preview.glance)) } icon: { icon(.water, Image(uiImage: preview.airAndWaterIcon)) } }
            // Prototype: currents at every NOAA station in the bay.
            BayMapView(dash: store, scrub: scrub)
                .tabItem { Label { Text(title(.bay, "Bay")) } icon: { icon(.bay, Image(systemName: "map")) } }
                .tag(Tab.bay)
            ScheduleView(store: store, schedules: schedules, fahrenheit: Temperature.fahrenheit(saved: temperatureUnit), drafts: drafts)
                .tabItem { Label { Text(title(.schedule, "Schedule")) } icon: { icon(.schedule, Image(systemName: "figure.open.water.swim")) } }
                .tag(Tab.schedule)
            }
            // Controls in every tab, and in the sheets they open. Without this they take the tab
            // bar's tint below.
            .tint(Palette.control)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: reloadTaps)
        // The selected tab is white, with iOS's highlight behind it.
        // Gray while the selected tab shows "Loading" or "Offline", to match its gray icon.
        .tint(store.userRefresh == .idle ? .white : Color(uiColor: Palette.secondaryUIColor))
        // Turns the refresh arrow 30 times a second, only while a refresh runs.
        .task(id: store.userRefresh == .loading) {
            while store.userRefresh == .loading, !Task.isCancelled {
                spinFrame += 1
                try? await Task.sleep(for: .seconds(1.0 / 30))
            }
        }
    }

    /// The tab's icon. On the selected tab, during a refresh that the user asked for: a turning
    /// refresh arrow, then a crossed-out wifi symbol if the app is offline. A tab bar icon can
    /// only be an image, so the arrow turns by swapping rotated images.
    private func icon(_ t: Tab, _ normal: Image) -> Image {
        guard t == tab else { return normal }
        switch store.userRefresh {
        case .idle: return normal
        case .loading: return Image(uiImage: Self.spinnerFrames[spinFrame % Self.spinnerFrames.count])
        case .offline: return Image(uiImage: Self.offlineIcon)
        }
    }

    private static let offlineIcon = UIImage(systemName: "wifi.slash", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))!
        .withTintColor(Palette.secondaryUIColor, renderingMode: .alwaysOriginal)

    @State private var spinFrame = 0
    @State private var showSources = false
    /// The Live tab's summary time, when it's away from now.
    @State private var livePicked: Date?
    /// Taps on the Live tab's Back to now bar. Its dial goes back to now each time.
    @State private var liveBackToNow = 0
    /// Goes up each time the user taps the selected tab to reload, for the haptic.
    @State private var reloadTaps = 0

    /// The tab's label, or "Loading" or "Offline" during a refresh that the user asked for.
    private func title(_ t: Tab, _ normal: String) -> String {
        guard t == tab else { return normal }
        switch store.userRefresh {
        case .idle: return normal
        case .loading: return "Loading"
        case .offline: return "Offline"
        }
    }

    private static let spinnerFrames: [UIImage] = {
        // Gray, not the tab's highlight color, so it reads as "loading".
        let symbol = UIImage(systemName: "arrow.clockwise", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))!
            .withTintColor(Palette.secondaryUIColor, renderingMode: .alwaysOriginal)
        let size = CGSize(width: 26, height: 26)
        return (0..<36).map { i in
            UIGraphicsImageRenderer(size: size).image { ctx in
                ctx.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
                ctx.cgContext.rotate(by: CGFloat(i) * .pi / 18)
                symbol.draw(in: CGRect(x: -symbol.size.width / 2, y: -symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height))
            }.withRenderingMode(.alwaysOriginal)
        }
    }()

    /// A scrolling tab with pull-to-refresh, redrawn every minute so "now" stays current.
    /// `picked`: the time it shows, or nil at now.
    /// `bottom`: pinned under the scrolling content, above the tab bar (the Live tab's dial).
    private func page<Content: View>(_ title: String, tab: Tab, picked: Date? = nil, backToNow: @escaping () -> Void = {},
                                     bottom: ((Date) -> AnyView)? = nil,
                                     @ViewBuilder content: @escaping (Date) -> Content) -> some View {
        let traveling = picked != nil
        return NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { tl in
                ScrollView {
                    // One container that changes its layout, so the webcam keeps playing as the window changes.
                    let boxes = layout.isWide
                        ? AnyLayout(LiveArrangement(sideBySide: layout == .sideBySide, height: liveRoom.height, fold: liveRoom.fold))
                        : AnyLayout(VStackLayout(spacing: 14))
                    boxes {
                        content(tl.date)
                        // "Updated …" is about now, so it goes during time travel, like the tab bar.
                        if !traveling { footer }
                    }
                    .padding(.horizontal, BoxStyle.margin).padding(.vertical, Self.liveMargin)
                }
                .onGeometryChange(for: LiveRoom.self) { g in
                    LiveRoom(height: g.size.height - 2 * Self.liveMargin,
                             fold: g.fold.map { $0.lowerBound - Self.liveMargin...$0.upperBound - Self.liveMargin })
                } action: { liveRoom = $0 }
                .refreshable { await store.refresh() }
                .safeAreaInset(edge: .bottom, spacing: 0) { if let bottom { bottom(tl.date) } }
            }
            .animation(.easeInOut(duration: 0.25), value: traveling)
            .backToNowBar(traveling: traveling, time: picked ?? now, action: backToNow)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
            .titleHiddenUnderTabBar()
        }
        .tag(tab)
    }
    private static let liveMargin: CGFloat = 8

    /// "Updated 9:05 AM", or "Offline · updated 9:05 AM" when the last check couldn't reach the API.
    /// Tapping it lists the sources.
    private var footer: some View {
        Button { showSources = true } label: {
            HStack(spacing: 4) {
                if let at = store.updatedAt {
                    Text(FooterText.text(updatedAt: at, offline: store.offline, now: AppClock.now()))
                } else if store.isLoading {
                    ProgressView().tint(.white)
                } else if store.offline {
                    Text("Offline")
                }
                Image(systemName: "info.circle")
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("dataFooter")
        .sheet(isPresented: $showSources) { SourcesView(store: store) }
    }
}
