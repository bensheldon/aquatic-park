import SwiftUI

/// Every third-party source our API fetches, and its fetched at: when our API last refreshed its
/// copy of that source's data. Opened from the footer. The app doesn't warn about old data or say which
/// source failed: an old fetched at shows that.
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
                                Text(s.fetchedAt.map { "Fetched at \(FooterText.when($0, now: AppClock.now()))" } ?? "Not fetched yet")
                                    .font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.secondary)
                            }
                            Text(s.usage).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                        }
                    }
                } header: {
                    if let at = store.updatedAt {
                        Text(FooterText.text(updatedAt: at, offline: store.offline, now: AppClock.now()) + " from the Aquatic Park API.")
                    }
                } footer: {
                    Text(About.credits)
                }
                Section {
                    Link("Privacy policy", destination: About.privacyURL)
                    Link("Support", destination: About.supportURL)
                }
            }
            .navigationTitle("Data sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
