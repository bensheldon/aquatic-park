import SwiftUI
import WebKit

/// SERC webcam: the latest YouTube still (refreshed every 60 s) underneath, with the live
/// embed in a WKWebView on top. If the embed fails, the still stays visible. Nothing covers the
/// player: the credit and the button are under it.
struct WebcamView: View {
    let streamID: String
    @State private var live = true
    @State private var liveFailed = false
    @State private var stillTick = Date()
    private var playing: Bool { live && !liveFailed }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                StillImage(streamID: streamID, tick: stillTick)
                if playing { YouTubeEmbed(streamID: streamID, failed: $liveFailed) }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 6) {
                Circle().fill(playing ? Color.red : Color.gray).frame(width: 8, height: 8)
                Text(playing ? "Live · South End Rowing Club, on YouTube" : "Still · South End Rowing Club, on YouTube").lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                Button {
                    if liveFailed { liveFailed = false; live = true } else { live.toggle() }
                } label: {
                    Label(playing ? "Still" : "Play", systemImage: playing ? "photo" : "play.fill")
                        .padding(.vertical, 3).padding(.leading, 12).contentShape(Rectangle())
                }
                .accessibilityLabel(playing ? "Show still image" : "Play live video")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .padding(.horizontal, 4)
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { stillTick = $0 }
        .onChange(of: streamID) { liveFailed = false }
    }
}

private struct StillImage: View {
    let streamID: String
    let tick: Date
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if failed {
                Text("Can’t reach the webcam").font(.system(size: 14)).foregroundStyle(Palette.secondary)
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
        } else {
            failed = true
        }
    }
}

/// YouTube embed with playsinline, muted autoplay, and the app's own ID as the referer
/// (YouTube asks every app for one, and refuses embeds without it). It's YouTube's privacy-enhanced
/// player, which doesn't use what's watched to choose videos or ads.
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
