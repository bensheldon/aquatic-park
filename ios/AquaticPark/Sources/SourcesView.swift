import SwiftUI

/// The notice about the data, every third-party source our API fetches with its fetched at (when our
/// API last refreshed its copy of that source's data), and the privacy policy. Opened from the footer.
struct SourcesView: View {
    let store: DashboardStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Before you swim") {
                    Text(About.notice).font(.system(size: 15)).foregroundStyle(Palette.primary)
                }
                Section {
                    ForEach(store.sources) { s in
                        if let url = s.url { Link(destination: url) { row(s) }.accessibilityHint("Opens the source’s website") } else { row(s) }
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
            .navigationTitle("About the data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ s: ProviderSource) -> some View {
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
}
