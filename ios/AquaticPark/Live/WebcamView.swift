import SwiftUI

/// SERC webcam: the latest YouTube still (refreshed every 60 s) underneath, with the live
/// embed in a WKWebView on top. If the embed fails, the still stays visible.
struct WebcamView: View {
    let streamID: String
    @Environment(\.screenLayout) private var layout
    @State private var live = true
    @State private var liveFailed = false
    @State private var stillTick = Date()

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The still is 4:3. On an iPhone it makes the box that tall; in a wide window it fills the box it has.
            let least: CGFloat? = layout.isWide ? 0 : nil, most: CGFloat? = layout.isWide ? .infinity : nil
            StillImage(streamID: streamID, tick: stillTick)
                .frame(minWidth: least, maxWidth: most, minHeight: least, maxHeight: most)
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
        .clipShape(BoxStyle.shape())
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
