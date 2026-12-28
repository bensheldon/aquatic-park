import SwiftUI

/// The Swims tab: the next schedules with their predicted conditions, then every session.
struct ScheduleView: View {
    let store: DashboardStore
    @Bindable var schedules: ScheduleStore
    let fahrenheit: Bool
    @State private var editing: Schedule?
    @Environment(\.scenePhase) private var scenePhase
    /// Which swims' Live Activities are up, to know which the user cleared.
    @State private var lockScreen = ScheduleActivities.Snapshot()
    /// Day files for schedules beyond v1/latest.json, by date (see `DayFeed`).
    @State private var days: [String: ParsedFeeds] = [:]

    /// The list shows every swim in this many days, and the next swim of any session beyond.
    static let listDays = 7

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { tl in
                list(now: AppClock.now())
                    .id(tl.date)
            }
            .navigationTitle("Schedule")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add schedule", systemImage: "plus") { editing = Schedule(start: Self.defaultStart()) }
                        .accessibilityIdentifier("addSwim")
                }
            }
            .sheet(item: $editing) { s in
                ScheduleEditor(session: s, isNew: !schedules.sessions.contains { $0.id == s.id },
                           onSave: { schedules.save($0) }, onDelete: { schedules.delete($0) })
            }
        }
        // Fetches the days that upcoming schedules need, again when the sessions or the data change.
        .task(id: "\(neededDays.joined(separator: ","))|\(store.updatedAt?.timeIntervalSince1970 ?? 0)") {
            let needed = neededDays
            if !needed.isEmpty { days = await DayFeed.load(needed) }
        }
        // Checked when the tab or the app appears and as the clock ticks, since the user clears one outside the app.
        .onAppear { lockScreen = ScheduleActivities.snapshot() }
        .onChange(of: scenePhase) { lockScreen = ScheduleActivities.snapshot() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in lockScreen = ScheduleActivities.snapshot() }
        .onChange(of: schedules.sessions) {
            Task { await ScheduleActivities.sync(feeds: store.feeds); lockScreen = ScheduleActivities.snapshot() }
        }
    }

    private func upcoming(now: Date) -> [ScheduleOccurrence] {
        ScheduleOccurrence.list(schedules.sessions, now: now, days: Self.listDays)
    }

    private var neededDays: [String] { DayFeed.needed(for: upcoming(now: AppClock.now()).map(\.start), latest: store.feeds) }

    @ViewBuilder private func list(now: Date) -> some View {
        if schedules.sessions.isEmpty {
            ContentUnavailableView {
                Label("No schedules", systemImage: "figure.open.water.swim")
            } description: {
                Text("Add the times you swim to see the forecasted conditions and an optional Live Activity on your lock screen.")
            } actions: {
                Button("Add schedule") { editing = Schedule(start: Self.defaultStart()) }.buttonStyle(.borderedProminent)
            }
        } else {
            // A swim that has started stays at the top while its own Live Activity should be showing,
            // so "Show on lock screen" has a place.
            let running = lockScreen.running(schedules.sessions, now: now), cleared = lockScreen.cleared(schedules.sessions, now: now)
            List {
                // A box for each swim, with its schedule and conditions. Tapping one edits its session.
                ForEach(running + upcoming(now: now)) { o in
                    // Once it starts, the conditions now, as its Live Activity shows.
                    let time = max(o.start, now)
                    Section {
                        Button { editing = o.session } label: {
                            ScheduleRow(occurrence: o, glance: Glance(at: time, feeds: DayFeed.feeds(at: time, latest: store.feeds, days: days), now: now), now: now, fahrenheit: fahrenheit)
                        }
                        .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { schedules.delete(o.session.id) } }
                        // A cleared Live Activity stays away until the user asks for it again.
                        if cleared.contains(o.id) {
                            Button {
                                Task { await ScheduleActivities.show(o.id, feeds: store.feeds); lockScreen = ScheduleActivities.snapshot() }
                            } label: {
                                Label("Show on lock screen", systemImage: "lock.rectangle.on.rectangle")
                            }
                            .accessibilityIdentifier("showLiveActivity")
                        }
                    }
                }
            }
            .listSectionSpacing(BoxStyle.gap)
        }
    }

    /// The next whole hour, in San Francisco.
    static func defaultStart(now: Date = AppClock.now()) -> Date {
        let cal = Schedule.calendar
        let hour = cal.dateInterval(of: .hour, for: now)?.end ?? now
        return hour
    }
}
