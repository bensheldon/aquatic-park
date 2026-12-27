import SwiftUI
import WidgetKit

#if !UI_BOARD // The UI board draws these views in its own app.
@main
#endif
struct AquaticParkApp: App {
    @State private var store = DashboardStore()
    var body: some Scene {
        WindowGroup {
            DashboardView(store: store).preferredColorScheme(.dark)
        }
        // Keeps weekly swims' Live Activities scheduled when the app isn't opened.
        .backgroundTask(.appRefresh(ScheduleActivities.refreshTask)) { await ScheduleActivities.backgroundRefresh() }
    }
}

/// The tabs at the bottom of the screen.
/// Water and Weather are two tabs onto the same water and weather screen, each with its own preview.
enum Tab: Hashable { case live, current, weather, water, bay, schedule }

struct DashboardView: View {
    /// Redraws when the °F/°C toggle changes.
    @AppStorage(Temperature.key) private var temperatureUnit = ""
    let store: DashboardStore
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
    @State private var schedules = ScheduleStore()

    var body: some View {
        tabs(now: now)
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
            if phase == .active, Refresh.onActive(now: Date(), updatedAt: store.updatedAt, offline: store.offline) {
                Task { await store.refresh() }
            }
        }
    }

    private func tabs(now: Date) -> some View {
        // The unit is passed in, so changing it redraws the tab bar labels.
        let preview = TabPreview(store: store, now: now, fahrenheit: Temperature.fahrenheit(saved: temperatureUnit))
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
            ScheduleView(store: store, schedules: schedules, fahrenheit: Temperature.fahrenheit(saved: temperatureUnit))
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
                    VStack(spacing: 14) {
                        content(tl.date)
                        // "Updated …" is about now, so it goes during time travel, like the tab bar.
                        if !traveling { footer }
                    }
                    .padding(.horizontal, BoxStyle.margin).padding(.vertical, 8)
                }
                .refreshable { await store.refresh() }
                .safeAreaInset(edge: .bottom, spacing: 0) { if let bottom { bottom(tl.date) } }
            }
            .animation(.easeInOut(duration: 0.25), value: traveling)
            .backToNowBar(traveling: traveling, time: picked ?? now, action: backToNow)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
        }
        .tag(tab)
    }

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

/// Short live readouts for the tab bar labels, falling back to the tab name without data.
@MainActor struct TabPreview {
    let store: DashboardStore
    let now: Date
    /// The temperature unit, from the °F/°C toggle or the phone's setting.
    var fahrenheit: Bool = Temperature.fahrenheit

    /// "1.3 kt ebb"
    var current: String {
        guard !store.current.isEmpty else { return "Current" }
        let v = Parsers.interp(store.current, at: now)
        if abs(v) < 0.05 { return "Slack" }
        return String(format: "%.1f kt %@", abs(v), v >= 0 ? "flood" : "ebb")
    }

    private var velocity: Double? { store.current.isEmpty ? nil : Parsers.interp(store.current, at: now) }

    /// Ebb green, flood blue, slack/unknown white.
    var currentColor: Color {
        guard let v = velocity, abs(v) >= 0.05 else { return .white }
        return v >= 0 ? Palette.flood : Palette.ebb
    }

    /// Wavy arrow matching the chart: ebb points left, flood right, slack is a wave with no head.
    /// In the current's color, or white on the selected tab.
    func currentIcon(selected: Bool) -> UIImage {
        let v = velocity ?? 0
        // Any current at all shows its direction, even at slack. Only 0.0 kt has no head.
        let dir: Int = velocity == nil || abs(v) < 0.05 ? 0 : (v >= 0 ? 1 : -1)
        // Tilted to show where the current is in its cycle, in 5° steps so a few images cover it.
        let tilt = dir == 0 ? 0 : (CurrentTilt.degrees(at: now, events: store.currentEvents) / 5).rounded() * 5
        // Shaft length for the speed, in tenths, for the same reason.
        let length = (CurrentTilt.length(speed: v, at: now, events: store.currentEvents) * 10).rounded() / 10
        let key = "\(dir) \(Int(tilt)) \(length) \(selected)"
        if let cached = Self.arrowCache[key] { return cached }
        let img = Self.wavyArrow(direction: dir, color: UIColor(selected ? .white : currentColor), tilt: tilt, length: length)
        Self.arrowCache[key] = img
        return img
    }
    private static var arrowCache: [String: UIImage] = [:]

    /// A wavy shaft, the same wave as the Water icon's, with a filled triangle head. `direction`: 1 right, -1 left,
    /// 0 no head. The wave runs up to the head's base, so the head doesn't swallow it. Drawn `.alwaysOriginal` so the tab bar keeps its color.
    /// `tilt`: degrees the head tips up (negative: down), turning about the center.
    /// `wavyArrow`, kept and reused: the Current tab's header asks for one on every scroll frame. The
    /// tilt is rounded to 2° and the length to 0.05, finer than the eye can tell at this size.
    static func cachedArrow(direction: Int, color: Color, size: CGFloat, tilt: Double, length: Double) -> UIImage {
        let t = (tilt / 2).rounded() * 2, l = (length * 20).rounded() / 20
        let key = "\(direction) \(t) \(l) \(size) \(color.description)"
        if let cached = bigArrowCache[key] { return cached }
        let img = wavyArrow(direction: direction, color: UIColor(color), size: size, tilt: t, length: l)
        if bigArrowCache.count > 400 { bigArrowCache.removeAll() }
        bigArrowCache[key] = img
        return img
    }
    private static var bigArrowCache: [String: UIImage] = [:]

    /// `length`: the shaft's share of its full length (see `CurrentTilt.length`).
    static func wavyArrow(direction: Int, color: UIColor, size: CGFloat = 25, tilt: Double = 0, length: Double = 1) -> UIImage {
        WavyArrow.image(direction: direction, color: color, size: size, tilt: tilt, length: length)
    }

    /// The conditions tab's label, always the same two values: the wind, then the water temperature, "4 kt · 59°F".
    var glance: String {
        let wind = hour.flatMap { $0.wind.split(separator: " ").last.map { "\($0) kt" } }
        let water = store.waterTempF.map { Temperature.degrees($0, fahrenheit: fahrenheit) }
        let parts = [wind, water].compactMap { $0 }
        return parts.isEmpty ? "Conditions" : parts.joined(separator: " · ")
    }

    /// The Water tab's icon: air quality above the wave, water quality below.
    var airAndWaterIcon: UIImage {
        let aqi = store.airQuality.isEmpty ? nil : AirQualityCategory(aqi: Parsers.interp(store.airQuality, at: now))
        return WaterQuality.airAndWaterIcon(air: aqi, water: quality)
    }

    var quality: WaterQuality {
        WaterQuality(beach: BeachStatus(status: store.cityStatus, date: store.cityStatusDate, at: now, now: now), city: store.citySample, surfrider: store.surfrider)
    }

    /// "54° · 6d": the icon's color already says the quality, so the label spends its room on
    /// how old the city's (weekly) sample is.
    var water: String {
        let age = sampleAge.map { $0 == 0 ? "today" : "\($0)d" }
        let parts = [store.waterTempF.map { Temperature.degrees($0, fahrenheit: fahrenheit) }, age].compactMap { $0 }
        return parts.isEmpty ? "Water" : parts.joined(separator: " · ")
    }

    /// Days since the city's latest sample (falling back to Surfrider's).
    private var sampleAge: Int? {
        guard let ymd = store.citySample?.date ?? store.surfrider?.date,
              let text = Parsers.sampledAgo(ymd, now: now) else { return nil }
        if text == "Sampled today" { return 0 }
        return Int(text.filter(\.isNumber))
    }

    /// "59°F · 5 kt": the water temperature and the wind, for the water and weather tab.
    var conditions: String {
        let parts = [store.waterTempF.map { Temperature.degrees($0, fahrenheit: fahrenheit) },
                     hour.flatMap { $0.wind.split(separator: " ").last.map { "\($0) kt" } }].compactMap { $0 }
        return parts.isEmpty ? "Water" : parts.joined(separator: " · ")
    }

    /// The nearest of eight arrows for a direction in degrees (0 is north, up).
    static func arrow(toward degrees: Double) -> String {
        let arrows = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
        let d = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return arrows[Int((d + 22.5) / 45) % 8]
    }

    /// "58°F · 10 kt ↘": the air temperature and the wind, with an arrow for where it blows.
    var weather: String {
        guard let h = hour else { return "Weather" }
        let parts = h.wind.split(separator: " ").map(String.init)
        let kt = parts.last ?? ""
        // An arrow pointing where the wind blows to (NWS gives where it comes from), as on the chart.
        let dir = parts.count > 1 ? Parsers.compassDegrees(parts[0]).map { " " + Self.arrow(toward: $0 + 180) } ?? "" : ""
        let temp = Temperature.degrees(Double(h.temp), fahrenheit: fahrenheit)
        return kt.isEmpty ? temp : "\(temp) · \(kt) kt\(dir)"
    }

    var weatherSymbol: String { hour.map { symbol(for: $0.sky, at: $0.t) } ?? "cloud.sun" }

    private var hour: HourForecast? { store.hours.last(where: { $0.t <= now }) ?? store.hours.first }
}
