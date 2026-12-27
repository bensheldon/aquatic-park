import SwiftUI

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
