import SwiftUI

/// The Swims tab: the next schedules with their predicted conditions, then every session.
struct ScheduleView: View {
    let store: DashboardStore
    @Bindable var schedules: ScheduleStore
    let fahrenheit: Bool
    /// Kept here, so opening another swim or tab, or resizing the window, doesn't lose an unsaved edit.
    @State private var drafts: ScheduleDrafts
    @State private var room = Room()
    @Environment(\.screenLayout) private var layout
    /// The same as in `layout`, but a sheet's binding from before a resize sees the change.
    @State private var isWide = false
    @Environment(\.scenePhase) private var scenePhase
    /// Which swims' Live Activities are up, to know which the user cleared.
    @State private var lockScreen = ScheduleActivities.Snapshot()
    /// Day files for schedules beyond v1/latest.json, by date (see `DayFeed`).
    @State private var days: [String: ParsedFeeds] = [:]

    /// The list shows every swim in this many days, and the next swim of any session beyond.
    static let listDays = 7

    /// The window's part for this tab, and where a fold crosses it.
    private struct Room: Equatable { var width: CGFloat = 0; var fold: ClosedRange<CGFloat>? }

    /// `drafts`: those it starts with.
    init(store: DashboardStore, schedules: ScheduleStore, fahrenheit: Bool, drafts: ScheduleDrafts = ScheduleDrafts()) {
        self.store = store; self.schedules = schedules; self.fahrenheit = fahrenheit
        _drafts = State(initialValue: drafts)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Schedule")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Add schedule", systemImage: "plus", action: add)
                            .accessibilityIdentifier("addSwim")
                    }
                }
                // Only the user's own dismissal cancels the edit. When the window gets wide, the sheet
                // closes too, and the editor moves beside the list.
                .sheet(item: Binding(get: { layout.isWide ? nil : drafts.open },
                                     set: { if $0 == nil, !isWide, let id = drafts.openID { drafts.close(id) } })) { editor($0, .sheet) }
        }
        .onChange(of: layout.isWide, initial: true) { isWide = layout.isWide }
        .onChange(of: schedules.sessions) { drafts.refresh(schedules.sessions) }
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

    /// The list, with the open editor beside it in a wide window, or below an open iPhone Duo's fold.
    private var content: some View {
        let open = layout.isWide ? drafts.open : nil, fold = open == nil ? nil : room.fold
        let arrangement = fold == nil ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return arrangement {
            TimelineView(.periodic(from: .now, by: 60)) { tl in
                list(now: AppClock.now())
                    .id(tl.date)
            }
            .frame(width: open == nil || fold != nil ? nil : listWidth, height: fold?.lowerBound)
            if let open {
                editor(open, fold == nil ? .pane : .lowPane)
                    // Another swim's editor starts at its top, without the keyboard.
                    .id(open.id)
                    .padding(.leading, fold == nil ? 0 : BoxStyle.margin).padding(.trailing, BoxStyle.margin)
                    .padding(.top, fold.map { $0.upperBound - $0.lowerBound } ?? 0).padding(.bottom, BoxStyle.gap)
            }
        }
        // The keyboard doesn't move the fold.
        .background {
            Color.clear.onGeometryChange(for: Room.self) { Room(width: $0.size.width, fold: $0.fold) } action: { room = $0 }
                .ignoresSafeArea(.keyboard)
        }
    }

    /// About half of a small window. A bigger one gives the editor more.
    private var listWidth: CGFloat { max(room.width * (layout == .sideBySide ? 0.42 : 0), min(room.width * 0.49, 370)).rounded() }

    private func editor(_ draft: ScheduleDraft, _ place: ScheduleEditor.Place) -> some View {
        ScheduleEditor(draft: Binding(get: { drafts[draft.id] ?? draft }, set: { drafts.update($0) }),
                       isNew: !schedules.sessions.contains { $0.id == draft.id }, place: place,
                       onSave: { if let edited = drafts[draft.id] { drafts.close(draft.id); schedules.save(edited.schedule) } },
                       onCancel: { drafts.close(draft.id) }, onDelete: { delete(draft.id) })
    }

    private func add() {
        drafts.add(Schedule(start: Self.defaultStart()), listed: Set(upcoming(now: AppClock.now()).map(\.session.id)))
    }

    private func delete(_ id: Schedule.ID) {
        drafts.close(id)
        schedules.delete(id)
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
                Button("Add schedule", action: add).buttonStyle(.borderedProminent)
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
                        Button { drafts.open(o.session) } label: {
                            ScheduleRow(occurrence: o, glance: Glance(at: time, feeds: DayFeed.feeds(at: time, latest: store.feeds, days: days), now: now), now: now, fahrenheit: fahrenheit,
                                        isEdited: drafts.isEdited(o.session.id))
                        }
                        .listRowBackground(layout.isWide && drafts.openID == o.session.id ? SelectedRow() : nil)
                        .accessibilityAddTraits(layout.isWide && drafts.openID == o.session.id ? .isSelected : [])
                        .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { delete(o.session.id) } }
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
            .contentMargins(.horizontal, layout.isWide ? BoxStyle.margin : nil, for: .scrollContent)
        }
    }

    /// The next whole hour, in San Francisco.
    static func defaultStart(now: Date = AppClock.now()) -> Date {
        let cal = Schedule.calendar
        let hour = cal.dateInterval(of: .hour, for: now)?.end ?? now
        return hour
    }
}

/// The outline of the swim whose editor is open beside the list.
private struct SelectedRow: View {
    var body: some View {
        Color(.secondarySystemGroupedBackground)
            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Palette.control, lineWidth: 2) }
    }
}
