import SwiftUI
import WidgetKit

#if !UI_BOARD // The UI board draws these views in its own app.
@main
#endif
struct AquaticParkWatchApp: App {
    var body: some Scene {
        WindowGroup { WatchView() }
    }
}

/// The watch app's data: the saved copy at once, then the API's.
@MainActor @Observable
final class WatchStore {
    private(set) var feeds = LatestFeed.saved()
    /// The last check couldn't reach the API. False until there's been one.
    private(set) var offline = false
    private var checked = false
    private var loading = false

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    /// When it last asked, so that offline it asks once a minute, not every time the clock ticks.
    private var askedAt = Date.distantPast

    func refreshIfNeeded(now: Date) async {
        guard !loading, !checked || (Refresh.onActive(now: now, updatedAt: feeds.updatedAt, offline: offline)
                                     && now.timeIntervalSince(askedAt) >= Refresh.next(offline: true)) else { return }
        loading = true
        askedAt = now
        defer { loading = false }
        let new = await LatestFeed.load(session: session)
        checked = true
        offline = new.failed.contains("api")
        if new.current != nil || feeds.current == nil { feeds = new }
        if !offline { WidgetCenter.shared.reloadAllTimelines() }
    }
}

struct WatchView: View {
    @State private var store = WatchStore()
    @State private var now = AppClock.now()
    /// The `-scrubHours N` launch argument starts at another time, as on the iPhone, for screenshots.
    @State private var scrub: CrownScrub = {
        var s = CrownScrub(); s.turn(to: UserDefaults.standard.double(forKey: "scrubHours"), now: AppClock.now()); return s
    }()
    /// The `-page N` launch argument opens another page, for screenshots.
    @State private var page = UserDefaults.standard.integer(forKey: "page")
    @Environment(\.scenePhase) private var phase

    private var time: Date { scrub.time(now: now) }

    var body: some View {
        TabView(selection: $page) {
            CurrentPage(moment: WatchMoment(at: time, feeds: store.feeds),
                        scrub: $scrub, now: now, dataEnd: store.feeds.current?.last?.t)
                .tag(0)
            WaterPage(g: Glance(at: time, feeds: store.feeds, now: now), time: time, scrub: $scrub, now: now, dataEnd: store.feeds.current?.last?.t,
                      footer: store.feeds.updatedAt.map { FooterText.text(updatedAt: $0, offline: store.offline, now: now) })
                .tag(1)
        }
        .tabViewStyle(.page)
        .task {
            // Follows the clock, and checks the API when it's due.
            while !Task.isCancelled {
                now = AppClock.now()
                await store.refreshIfNeeded(now: now)
                try? await Task.sleep(for: .seconds(min(AppClock.tick, 15)))
            }
        }
        .onChange(of: phase) { _, new in
            if new == .active { now = AppClock.now(); Task { await store.refreshIfNeeded(now: now) } }
        }
    }
}

/// Lets the Digital Crown turn through time.
private struct CrownTime: ViewModifier {
    @Binding var scrub: CrownScrub
    let now: Date
    let dataEnd: Date?
    @State private var crown = 0.0

    func body(content: Content) -> some View {
        let r = CrownScrub.range(now: now, dataEnd: dataEnd)
        content
            .focusable()
            .digitalCrownRotation($crown, from: r.lowerBound, through: r.upperBound, by: CrownScrub.step,
                                  sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) { _, h in if !scrub.turn(to: h, now: now), h != 0 { crown = 0 } }
            // Back to now, or turned on the other page.
            .onChange(of: scrub.hours, initial: true) { _, h in if abs(crown - h) > CrownScrub.step / 2 { crown = h } }
    }
}

/// "Now", or the time the crown is at in amber. Tapping it goes back to now.
private struct TimeLabel: View {
    @Binding var scrub: CrownScrub
    let time: Date
    let now: Date
    var short = false

    var body: some View {
        Group {
            if scrub.traveling {
                Button { scrub.backToNow() } label: {
                    HStack(spacing: 4) {
                        // Hidden from VoiceOver, which would read the symbol's own name, and that differs by direction.
                        Image(systemName: BackToNow.symbol(showing: time, now: now)).accessibilityHidden(true)
                        Text(Self.day.string(from: time) + " " + WatchTimes.text(time, short: short))
                    }
                }
                .buttonStyle(.plain).foregroundStyle(Palette.travel)
                .accessibilityHint("Back to now")
            } else {
                Text("Now").foregroundStyle(Palette.secondary)
            }
        }
        .font(.system(size: 15, weight: .medium))
    }

    private static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEE"; return f
    }()
}

/// The current, with the chart and what's next.
private struct CurrentPage: View {
    let moment: WatchMoment
    @Binding var scrub: CrownScrub
    let now: Date
    let dataEnd: Date?
    private var g: Glance { moment.glance }

    var body: some View {
        // The width decides how every time on the page is written.
        GeometryReader { geo in
            page(short: WatchTimes.short(moment.upcoming, width: geo.size.width)).frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(.horizontal, 4)
        .modifier(CrownTime(scrub: $scrub, now: now, dataEnd: dataEnd))
    }

    private func page(short: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            TimeLabel(scrub: $scrub, time: moment.time, now: now, short: short)
            // The arrow goes first on a small watch: the words say the direction too.
            ViewThatFits(in: .horizontal) {
                header(38, words: 15, arrow: true)
                header(38, words: 15); header(34, words: 14); header(30, words: 13); header(26, words: smallestText)
            }
            .foregroundStyle(g.currentColor)
            TideCurrentChart(window: moment.chart, traveling: scrub.traveling).padding(.vertical, 2)
            ForEach(Array(moment.upcoming.enumerated()), id: \.offset) { _, e in
                ViewThatFits(in: .horizontal) { row(e, 15, short); row(e, 14, short); row(e, 13, short); row(e, smallestText, short) }
            }
        }
    }

    /// "2.0 kt" with "building ebb".
    private func header(_ size: CGFloat, words: CGFloat, arrow: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(g.current.map { String(format: "%.1f", abs($0)) } ?? "–")
                .font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
            VStack(alignment: .leading, spacing: 0) {
                Text(g.current == nil ? "No data" : "kt")
                if let kind = g.kind { Text(kind.lowercased()) }
            }
            .font(.system(size: words, weight: .semibold, design: .rounded))
            if arrow { Spacer(minLength: 0); CurrentArrow(glance: g, size: 32) }
        }
        .lineLimit(1)
    }

    /// "Max ebb 2.7 kt   2:49 pm", or "2:49p" when it's short.
    private func row(_ e: Event, _ size: CGFloat, _ short: Bool) -> some View {
        HStack(spacing: 0) {
            Text(WatchMoment.name(e))
            Spacer(minLength: 7)
            Text(WatchTimes.text(e.t, short: short)).monospacedDigit()
        }
        .font(.system(size: size, weight: .medium)).foregroundStyle(e.color).lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// The water, the air, the wind and the AQI, one per line.
private struct WaterPage: View {
    let g: Glance
    let time: Date
    @Binding var scrub: CrownScrub
    let now: Date
    let dataEnd: Date?
    let footer: String?

    var body: some View {
        // Six rows and the time have to fit on the smallest watch.
        VStack(alignment: .leading, spacing: 2) {
            TimeLabel(scrub: $scrub, time: time, now: now)
            ForEach(g.watchRows(ahead: scrub.hours > 0, fahrenheit: Temperature.systemFahrenheit), id: \.label) { row($0) }
            Spacer(minLength: 0)
            if let footer { Text(footer).font(.system(size: 13)).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.9) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .modifier(CrownTime(scrub: $scrub, now: now, dataEnd: dataEnd))
    }

    @ViewBuilder private func row(_ r: WatchRow) -> some View {
        if r.label == "Beach" {
            // The label gives way on the smallest watches, so the warning's age is never cut off.
            ViewThatFits(in: .horizontal) { line(r, 16); line(r, 14.5); line(r, 14.5, gap: 2); line(r, 14.5, label: false) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(g.beach.sentence ?? "")
        } else {
            line(r, 18).accessibilityElement(children: .combine)
        }
    }

    private func line(_ r: WatchRow, _ size: CGFloat, gap: CGFloat = 6, label: Bool = true) -> some View {
        HStack(spacing: gap) {
            if label { Text(r.label).font(.system(size: 15)).foregroundStyle(Palette.secondary).frame(width: 54, alignment: .leading) }
            Dotted(r.value ?? "–", dot: r.value == nil ? nil : r.dot, lessThanSize: 13, symbol: r.symbol)
                .font(.system(size: size, weight: .medium, design: .rounded)).lineLimit(1)
                .minimumScaleFactor(r.label == "Beach" ? 1 : 0.7)
        }
    }
}
