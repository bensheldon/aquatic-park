import SwiftUI

/// The footer's text. Updated at is when the app last refreshed its copy of data from its API.
enum FooterText {
    static func text(updatedAt: Date, offline: Bool, now: Date) -> String {
        let at = SourcesView.when(updatedAt, now: now)
        return offline ? "Offline · updated \(at)" : "Updated \(at)"
    }
}

/// Every third-party source our API fetches, and its fetched at: when our API last refreshed its
/// copy of that source's data. Opened from the footer.
struct SourcesView: View {
    let store: DashboardStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.sources) { s in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(s.displayName).foregroundStyle(Palette.primary)
                                Spacer()
                                Text(s.fetchedAt.map { "Fetched at \(Self.when($0, now: AppClock.now()))" } ?? "Not fetched yet")
                                    .font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.secondary)
                            }
                            Text(s.usage).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                        }
                    }
                } footer: {
                    if let at = store.updatedAt {
                        Text(FooterText.text(updatedAt: at, offline: store.offline, now: AppClock.now()) + " from the Aquatic Park API.")
                    }
                }
            }
            .navigationTitle("Data sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    /// "9:55 AM" today, "Yesterday 9:55 AM", or "Mon 9:55 AM" further back, in San Francisco time.
    static func when(_ t: Date, now: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: t), to: cal.startOfDay(for: now)).day ?? 0
        let time = timeFormatter.string(from: t)
        switch days {
        case ...0: return time
        case 1: return "yesterday \(time)"
        default: return "\(dayFormatter.string(from: t)) \(time)"
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.timeZone = sfTimeZone; f.dateFormat = "h:mm a"; return f
    }()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.timeZone = sfTimeZone; f.dateFormat = "EEE"; return f
    }()
}
