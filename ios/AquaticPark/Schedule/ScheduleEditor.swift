import SwiftUI

/// Adds or edits a session. The time and date are ordinary rows, each with its value in a pill
/// that opens a picker.
struct ScheduleEditor: View {
    /// Where it is: in a sheet, or in a box beside the list of a wide window.
    enum Place {
        case sheet, pane
        /// A box below an open iPhone Duo's fold, which is wide but not tall.
        case lowPane
    }

    @Binding var draft: ScheduleDraft
    let isNew: Bool
    var place = Place.sheet
    let onSave: () -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void

    private var session: Schedule { draft.schedule }
    private var title: String { isNew ? "Add schedule" : "Edit schedule" }
    private var save: some View { Button("Save", action: onSave).accessibilityIdentifier("saveSwim") }
    /// Lighter than the pane's box. A sheet's rows have their usual color.
    private var rowColor: Color? { place == .sheet ? nil : Color(.tertiarySystemGroupedBackground) }

    var body: some View {
        if place == .sheet {
            NavigationStack {
                Form { swim; activities; delete }
                    .environment(\.timeZone, sfTimeZone)
                    .navigationTitle(title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
                        ToolbarItem(placement: .confirmationAction) { save }
                    }
            }
        } else {
            VStack(spacing: 0) {
                HStack {
                    Button("Cancel", action: onCancel).frame(maxWidth: .infinity, alignment: .leading)
                    Text(title).fontWeight(.semibold).foregroundStyle(Palette.primary).accessibilityAddTraits(.isHeader).layoutPriority(1)
                    save.fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .trailing)
                }
                // It stops growing where a navigation bar's text does.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(.horizontal, BoxStyle.padding + 4).padding(.top, 14).padding(.bottom, 10)
                HStack(spacing: 0) {
                    if place == .lowPane {
                        Form { swim }
                        Form { activities; delete }
                    } else {
                        Form { swim; activities; delete }
                    }
                }
                .contentMargins(.horizontal, BoxStyle.padding, for: .scrollContent)
                .contentMargins(.top, 0, for: .scrollContent)
                .scrollContentBackground(.hidden)
                .environment(\.timeZone, sfTimeZone)
            }
            .box()
            .clipShape(BoxStyle.shape())
            .accessibilityElement(children: .contain)
        }
    }

    private var swim: some View {
        Section {
            LabeledContent("Label") {
                TextField(Schedule.defaultName, text: $draft.schedule.label).multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("label")
            }
            DatePicker("Time", selection: $draft.schedule.start, displayedComponents: .hourAndMinute)
                .datePickerStyle(.compact)
                .accessibilityIdentifier("time")
            Toggle("Repeats", isOn: Binding(get: { session.repeats },
                                            set: { draft.setRepeats($0, now: AppClock.now()) }))
                .accessibilityIdentifier("repeats")
            if session.repeats {
                WeekdayCircles(selected: session.weekdays) { draft.toggle($0) }
            } else {
                DatePicker("Date", selection: $draft.schedule.start, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .accessibilityIdentifier("date")
            }
        }
        .listRowBackground(rowColor)
    }

    /// Each entry: how many hours before, and the time that comes to, which updates with
    /// the hours and the swim's time. The choices show their times too.
    private var activities: some View {
        Section {
            // The start itself, independent of the entries.
            Toggle(isOn: $draft.schedule.atStart) {
                Text("At start · \(SchedulePlanner.appearsText(start: session.start, hours: 0))")
            }
            .accessibilityIdentifier("atStart")
            ForEach(session.hoursBefore, id: \.self) { h in
              VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Menu {
                        Picker(Self.hoursText(h), selection: Binding(get: { h }, set: { new in draft.schedule.hoursBefore = session.hoursBefore.map { $0 == h ? new : $0 } })) {
                            ForEach(SchedulePlanner.hourChoices.filter { $0 == h || !session.hoursBefore.contains($0) }, id: \.self) { c in
                                Text(Self.entryText(c, start: session.start)).tag(c)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if place == .sheet { Text(Self.hoursText(h)) } else { Text(Self.hoursText(h)).multilineTextAlignment(.leading) }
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
                                                        set: { if $0 { draft.schedule.nowHours.insert(h) } else { draft.schedule.nowHours.remove(h) } })) {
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
            .onDelete { draft.schedule.hoursBefore.remove(atOffsets: $0) }
            if session.hoursBefore.count < SchedulePlanner.hourChoices.count {
                Button("Add time before", systemImage: "plus") {
                    let used = Set(session.hoursBefore)
                    let next = ((session.hoursBefore.last ?? 0) + 1...24).first { !used.contains($0) } ?? SchedulePlanner.hourChoices.first { !used.contains($0) }
                    if let next { draft.schedule.hoursBefore.append(next) }
                }
                .accessibilityIdentifier("addHoursBefore")
            }
        } header: {
            Text("Live Activities")
        } footer: {
            Text(SchedulePlanner.explanation(session))
        }
        .listRowBackground(rowColor)
    }

    @ViewBuilder private var delete: some View {
        if !isNew {
            Section {
                Button("Delete schedule", role: .destructive, action: onDelete)
                    .frame(maxWidth: .infinity)
            }
            .listRowBackground(rowColor)
        }
    }

    /// "10 hours before".
    static func hoursText(_ h: Int) -> String { h == 1 ? "1 hour before" : "\(h) hours before" }
    /// "10 hours before · 6:00 AM", naming the day if it isn't the swim's.
    static func entryText(_ h: Int, start: Date) -> String { "\(hoursText(h)) · \(SchedulePlanner.appearsText(start: start, hours: h))" }
}
