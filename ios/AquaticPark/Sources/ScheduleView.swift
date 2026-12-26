import SwiftUI

/// The swim sessions the user has planned, saved in the App Group.
@MainActor @Observable final class ScheduleStore {
    var sessions: [Schedule] = Schedules.pruned(Schedules.load(), now: AppClock.now()) {
        didSet { Schedules.save(sessions); ScheduleActivities.scheduleRefresh() }
    }

    func save(_ s: Schedule) {
        if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s } else { sessions.append(s) }
        sessions.sort { Self.sortKey($0) < Self.sortKey($1) }
    }

    func delete(_ id: Schedule.ID) { sessions.removeAll { $0.id == id } }

    /// By time of day, as the Clock app sorts alarms.
    private static func sortKey(_ s: Schedule) -> Int {
        let c = Schedule.calendar.dateComponents([.hour, .minute], from: s.start)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

/// The Swims tab: the next schedules with their predicted conditions, then every session.
struct ScheduleView: View {
    let store: DashboardStore
    @Bindable var schedules: ScheduleStore
    let fahrenheit: Bool
    @State private var editing: Schedule?
    /// Swims whose Live Activity the user dismissed (see `ScheduleActivityLog`).
    @State private var dismissed: Set<String> = []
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
        // Checked when the tab appears and as the clock ticks, since a dismissal happens outside the app.
        .onAppear { dismissed = ScheduleActivities.dismissedSwims() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in dismissed = ScheduleActivities.dismissedSwims() }
        .onChange(of: schedules.sessions) { Task { await ScheduleActivities.sync(feeds: store.feeds, sessions: schedules.sessions) } }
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
            let upcoming = upcoming(now: now)
            List {
                // A box for each swim, with its schedule and conditions. Tapping one edits its session.
                ForEach(upcoming) { o in
                    Section {
                        Button { editing = o.session } label: {
                            ScheduleRow(occurrence: o, glance: Glance(at: o.start, feeds: DayFeed.feeds(at: o.start, latest: store.feeds, days: days), now: now), now: now, fahrenheit: fahrenheit)
                        }
                        .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { schedules.delete(o.session.id) } }
                        // A dismissed Live Activity stays dismissed until the user asks for it again.
                        if dismissed.contains(o.id) {
                            Button {
                                Task { await ScheduleActivities.show(o.id, feeds: store.feeds); dismissed = ScheduleActivities.dismissedSwims() }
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

/// One coming swim: when, then the conditions predicted for its start.
private struct ScheduleRow: View {
    let occurrence: ScheduleOccurrence
    let glance: Glance
    let now: Date
    let fahrenheit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(Self.day(occurrence.start, now: now) + " " + Glance.clock(occurrence.start)).font(.headline).foregroundStyle(Palette.primary)
                    // Wraps rather than being cut off beside a long label.
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                // The schedule: "Lunch swim, Weekdays". A one-time swim's date is already above.
                Text(occurrence.session.repeats ? occurrence.session.wrappingSummary : (occurrence.session.label.isEmpty ? "Once" : occurrence.session.label))
                    .font(.subheadline).foregroundStyle(Palette.secondary)
                    // A long one wraps too, so nothing is cut off.
                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
            }
            if let speed = glance.speedText {
                // One line, a little tighter or smaller where it doesn't fit, such as on a small iPhone.
                ViewThatFits(in: .horizontal) {
                    current(speed, spacing: 8, next: .subheadline).lineLimit(1)
                    current(speed, spacing: 5, next: .subheadline).lineLimit(1)
                    current(speed, spacing: 5, next: .footnote).lineLimit(1)
                    current(speed, spacing: 8, next: .subheadline)
                }
            }
            // Further ahead, the weather may reach a swim before the current does.
            if glance.speedText != nil || glance.windKt != nil {
                let parts = glance.scheduleParts(now: now, fahrenheit: fahrenheit)
                if let first = parts.first {
                    parts.dropFirst().reduce(first.styled) { Text("\($0)\u{00A0}· \($1.styled)") }
                        .font(.subheadline).foregroundStyle(Palette.primary)
                        .accessibilityLabel(parts.map { $0.spoken ?? $0.text }.joined(separator: ", "))
                }
            } else {
                Text("Conditions come closer to the time").font(.subheadline).foregroundStyle(Palette.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// The current at the start, then the next slack or peak.
    private func current(_ speed: String, spacing: CGFloat, next font: Font) -> some View {
        HStack(spacing: spacing) {
            Image(uiImage: WavyArrow.image(direction: glance.direction, color: UIColor(glance.color), size: 22, tilt: glance.tilt, length: glance.length))
                .accessibilityHidden(true)
            // Colored by the current, as on the Current tab.
            Text(speed).font(.body.weight(.semibold)).foregroundStyle(glance.color)
            Text(glance.kindAfterSpeed ?? "").foregroundStyle(glance.direction == 0 ? Palette.primary : glance.color)
            Spacer(minLength: 0)
            if let next = glance.nextText { Text(next).font(font).foregroundStyle(Palette.secondary) }
        }
    }

    /// "Today", "Tomorrow", or "Thu, Dec 24".
    static func day(_ t: Date, now: Date) -> String {
        let cal = Schedule.calendar
        if cal.isDate(t, inSameDayAs: now) { return "Today" }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(t, inSameDayAs: tomorrow) { return "Tomorrow" }
        return dayFormatter.string(from: t)
    }
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEE, MMM d"; return f
    }()
}

/// One value in a schedule's line. The air and water quality have their icon in front, in the
/// status's color.
struct SchedulePart {
    var text: String
    var symbol: String?
    var color: Color?
    /// What VoiceOver says, if not the text.
    var spoken: String?

    /// The last word stays with the one before it, and the icon with its value, so a line never
    /// starts with only the wind's arrow.
    var styled: Text {
        var glued = text
        if let space = glued.lastIndex(of: " ") { glued.replaceSubrange(space...space, with: "\u{00A0}") }
        guard let symbol else { return Text(glued) }
        return Text("\(Text(QualitySymbol.image(symbol)).foregroundStyle(color ?? Palette.primary))\u{00A0}\(glued)")
    }
}

extension Glance {
    /// "Forecast water 58°F · Good · Wind 12 kt NW ↘ · AQI 38", with whatever the data covers. A
    /// beach warning takes the place of "Good" or "Poor". Without a recent status from the city, a
    /// sample that passed shows its count and age instead of "Good".
    func scheduleText(now: Date, fahrenheit: Bool) -> String {
        scheduleParts(now: now, fahrenheit: fahrenheit).map(\.text).joined(separator: " · ")
    }

    func scheduleParts(now: Date, fahrenheit: Bool) -> [SchedulePart] {
        [waterTempF.map { SchedulePart(text: (Scrub.isAhead(time, now: now) ? "Forecast water " : "Water ") + Temperature.degrees($0, fahrenheit: fahrenheit)) },
         beach.listText.map { SchedulePart(text: $0, spoken: beach.sentence) }
            ?? quality.map { SchedulePart(text: $0.over ? "Poor" : beach.safe ? "Good" : sampleText($0), symbol: QualitySymbol.water, color: qualityColor, spoken: qualitySpoken) },
         windKt.map { SchedulePart(text: "Wind " + [String($0) + " kt", windFrom, windArrow].compactMap { $0 }.joined(separator: " ")) },
         aqi.map { SchedulePart(text: "AQI \($0)", symbol: QualitySymbol.air, color: aqiColor, spoken: aqiSpoken) }].compactMap { $0 }
    }

    /// "52 MPN, 3d ago": the sample without a verdict, when the city hasn't said the beach is safe.
    private func sampleText(_ q: CitySample) -> String {
        ["\(q.value) MPN", BeachStatus.shortAge(sampleDays)].compactMap { $0 }.joined(separator: ", ")
    }

    /// Flood blue, ebb green, slack in the value color.
    var color: Color {
        switch direction { case 1: Palette.flood; case -1: Palette.ebb; default: Palette.primary }
    }
}

/// Adds or edits a session. The time and date are ordinary rows, each with its value in a pill
/// that opens a picker.
struct ScheduleEditor: View {
    @State var session: Schedule
    let isNew: Bool
    let onSave: (Schedule) -> Void
    let onDelete: (Schedule.ID) -> Void
    @State private var repeatDays: RepeatDays
    @Environment(\.dismiss) private var dismiss

    init(session: Schedule, isNew: Bool, onSave: @escaping (Schedule) -> Void, onDelete: @escaping (Schedule.ID) -> Void) {
        _session = State(initialValue: session)
        _repeatDays = State(initialValue: RepeatDays(session))
        self.isNew = isNew; self.onSave = onSave; self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Label") {
                        TextField("Schedule", text: $session.label).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("label")
                    }
                    DatePicker("Time", selection: $session.start, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.compact)
                        .accessibilityIdentifier("time")
                    Toggle("Repeats", isOn: Binding(get: { session.repeats },
                                                    set: { repeatDays.setRepeats($0, for: &session, now: AppClock.now()) }))
                        .accessibilityIdentifier("repeats")
                    if session.repeats {
                        WeekdayCircles(selected: session.weekdays) { repeatDays.toggle($0, for: &session) }
                    } else {
                        DatePicker("Date", selection: $session.start, displayedComponents: .date)
                            .datePickerStyle(.compact)
                            .accessibilityIdentifier("date")
                    }
                }
                // Each entry: how many hours before, and the time that comes to, which updates with
                // the hours and the swim's time. The choices show their times too.
                Section {
                    // The start itself, independent of the entries.
                    Toggle(isOn: $session.atStart) {
                        Text("At start · \(SchedulePlanner.appearsText(start: session.start, hours: 0))")
                    }
                    .accessibilityIdentifier("atStart")
                    ForEach(session.hoursBefore, id: \.self) { h in
                      VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Menu {
                                Picker(Self.hoursText(h), selection: Binding(get: { h }, set: { new in session.hoursBefore = session.hoursBefore.map { $0 == h ? new : $0 } })) {
                                    ForEach(SchedulePlanner.hourChoices.filter { $0 == h || !session.hoursBefore.contains($0) }, id: \.self) { c in
                                        Text(Self.entryText(c, start: session.start)).tag(c)
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(Self.hoursText(h))
                                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                                }
                            }
                            .accessibilityIdentifier("hoursBefore\(h)")
                            Spacer()
                            Text(SchedulePlanner.appearsText(start: session.start, hours: h)).foregroundStyle(Palette.primary)
                        }
                        // What this one shows: the conditions now, or those forecast for the start.
                        // Side by side, or stacked when the text is large or the phone narrow.
                        let choice = Picker("Conditions", selection: Binding(get: { session.nowHours.contains(h) },
                                                                set: { if $0 { session.nowHours.insert(h) } else { session.nowHours.remove(h) } })) {
                            Text("Now").tag(true)
                            Text("Scheduled").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                        .accessibilityIdentifier("conditions\(h)")
                        ViewThatFits(in: .horizontal) {
                            HStack { Text("Conditions").foregroundStyle(Palette.secondary); Spacer(minLength: 8); choice }
                            VStack(alignment: .leading, spacing: 6) { Text("Conditions").foregroundStyle(Palette.secondary); choice }
                        }
                      }
                    }
                    .onDelete { session.hoursBefore.remove(atOffsets: $0) }
                    if session.hoursBefore.count < SchedulePlanner.hourChoices.count {
                        Button("Add time before", systemImage: "plus") {
                            let used = Set(session.hoursBefore)
                            let next = ((session.hoursBefore.last ?? 0) + 1...24).first { !used.contains($0) } ?? SchedulePlanner.hourChoices.first { !used.contains($0) }
                            if let next { session.hoursBefore.append(next) }
                        }
                        .accessibilityIdentifier("addHoursBefore")
                    }
                } header: {
                    Text("Live Activity")
                } footer: {
                    Text(SchedulePlanner.explanation(session))
                }
                if !isNew {
                    Section {
                        Button("Delete schedule", role: .destructive) { onDelete(session.id); dismiss() }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .environment(\.timeZone, sfTimeZone)
            .navigationTitle(isNew ? "Add schedule" : "Edit schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(session); dismiss() }.accessibilityIdentifier("saveSwim")
                }
            }
        }
    }

    /// "10 hours before".
    static func hoursText(_ h: Int) -> String { h == 1 ? "1 hour before" : "\(h) hours before" }
    /// "10 hours before · 6:00 AM", naming the day if it isn't the swim's.
    static func entryText(_ h: Int, start: Date) -> String { "\(hoursText(h)) · \(SchedulePlanner.appearsText(start: start, hours: h))" }

}

/// One row of circles, M T W T F S S, filled on the days a schedule repeats. They share the row's
/// width, and the letters shrink to fit their circle, so all seven fit on a narrow phone and with
/// large text.
private struct WeekdayCircles: View {
    let selected: Set<Int>
    let toggle: (Int) -> Void
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Schedule.weekdayOrder, id: \.self) { d in
                let on = selected.contains(d)
                Button { toggle(d) } label: {
                    Text(Schedule.name(d).prefix(1))
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.3)
                        .foregroundStyle(Palette.primary)
                        .padding(6)
                        .frame(maxWidth: 44, maxHeight: 44)
                        .background(Circle().fill(on ? Palette.control : .clear))
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Schedule.name(d))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("weekday\(d)")
            }
        }
    }
}
