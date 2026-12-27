import SwiftUI
import WebKit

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
