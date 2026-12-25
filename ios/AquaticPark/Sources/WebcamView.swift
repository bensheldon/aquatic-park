import SwiftUI
import WebKit

/// SERC webcam: the latest YouTube still (refreshed every 60 s) underneath, with the live
/// embed in a WKWebView on top. If the embed fails, the still stays visible.
struct WebcamView: View {
    let streamID: String
    @State private var live = true
    @State private var liveFailed = false
    @State private var stillTick = Date()

    var body: some View {
        ZStack(alignment: .topLeading) {
            StillImage(streamID: streamID, tick: stillTick)
            if live && !liveFailed {
                YouTubeEmbed(streamID: streamID, failed: $liveFailed)
            }
            HStack(spacing: 6) {
                Circle().fill(live && !liveFailed ? Color.red : Color.gray).frame(width: 8, height: 8)
                Text(live && !liveFailed ? "Live · SERC" : "Still · SERC").font(.system(size: 11, weight: .semibold))
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.black.opacity(0.55), in: Capsule())
            .foregroundStyle(Palette.primary)
            .padding(8)
            .allowsHitTesting(false)
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topTrailing) {
            Button {
                if liveFailed { liveFailed = false; live = true } else { live.toggle() }
            } label: {
                Image(systemName: live && !liveFailed ? "photo" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(8)
                    .background(.black.opacity(0.55), in: Circle())
                    .foregroundStyle(Palette.primary)
            }
            .padding(8)
            .accessibilityLabel(live && !liveFailed ? "Show still image" : "Play live video")
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { stillTick = $0 }
        .onChange(of: streamID) { liveFailed = false }
    }
}

private struct StillImage: View {
    let streamID: String
    let tick: Date
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.black
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ProgressView().tint(.white)
            }
        }
        .clipped()
        .task(id: "\(streamID)-\(tick.timeIntervalSince1970)") { await load() }
    }

    private func load() async {
        // Cache-buster: YouTube refreshes this every few minutes.
        let ts = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: "https://i.ytimg.com/vi/\(streamID)/hqdefault_live.jpg?t=\(ts)") else { return }
        var r = URLRequest(url: url)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        if let (data, _) = try? await URLSession.shared.data(for: r), let img = UIImage(data: data) {
            image = img
        }
    }
}

/// YouTube embed with playsinline, muted autoplay, and the app's own ID as the referer (YouTube refuses embeds without one).
/// It's YouTube's privacy-enhanced player. The App Privacy answers rely on that and on not keeping its cookies.
struct YouTubeEmbed: UIViewRepresentable {
    let streamID: String
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(failed: $failed) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // YouTube's cookies aren't kept after the app closes.
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.navigationDelegate = context.coordinator
        load(web)
        context.coordinator.loadedID = streamID
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        if context.coordinator.loadedID != streamID {
            context.coordinator.loadedID = streamID
            load(web)
        }
    }

    /// The app's bundle ID as a web address, the form YouTube asks for.
    static let referer = "https://" + (Bundle.main.bundleIdentifier ?? "com.bensheldon.aquaticpark").lowercased()

    private func load(_ web: WKWebView) {
        let params = "autoplay=1&mute=1&controls=1&playsinline=1&rel=0&modestbranding=1"
        guard let url = URL(string: "https://www.youtube-nocookie.com/embed/\(streamID)?\(params)") else { return }
        var r = URLRequest(url: url)
        r.setValue(Self.referer, forHTTPHeaderField: "Referer")
        web.load(r)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var failed: Binding<Bool>
        var loadedID: String?
        init(failed: Binding<Bool>) { self.failed = failed }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed.wrappedValue = true }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed.wrappedValue = true }
    }
}
