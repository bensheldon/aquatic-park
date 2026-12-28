import SwiftUI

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
                        TextField(Schedule.defaultName, text: $session.label).multilineTextAlignment(.trailing)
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
                    Text("Live Activities")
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
