import SwiftUI
import WidgetKit

/// Draws this device's pictures one after another. `bin/ui-board` starts it with:
/// - `-boardOut`: the folder on the Mac for the pictures
/// - `-boardDevice`: which `Device` this simulator is
/// - `-boardTry`: what to change in the picture, such as "current=slack|scrub=6"
/// - `-boardStore`: YES to draw the App Store's screenshots instead of the board's pictures
/// - `-boardOnly`: IDs or surfaces' letters, such as "W3,L". Everything if it's missing.
@MainActor @Observable final class Studio {
    /// The real app, while it's being photographed.
    private(set) var stage: AnyView?
    private(set) var count = 0

    private let out = URL(fileURLWithPath: UserDefaults.standard.string(forKey: "boardOut") ?? NSTemporaryDirectory())
    private let device = UserDefaults.standard.string(forKey: "boardDevice") ?? ""
    private let only = (UserDefaults.standard.string(forKey: "boardOnly") ?? "").split(separator: ",").map { $0.uppercased() }

    /// Drawing the App Store's screenshots. The webcam and the map get fuller stand-ins there.
    static let store = UserDefaults.standard.bool(forKey: "boardStore")

    func run(_ draw: (Picture, Studio) async -> Void) async {
        UserDefaults.standard.set(SampleServer.base, forKey: "apiBaseURL")
        let list = try! JSONSerialization.data(withJSONObject: Picture.all.map(\.json), options: [.prettyPrinted, .sortedKeys])
        try! list.write(to: out.appendingPathComponent("pictures-\(device).json"))
        let changes = (UserDefaults.standard.string(forKey: "boardTry") ?? "").split(separator: "|").map(String.init)
        // Until it has stayed that way for 2 seconds.
        var steady = device == "duo" ? 0 : 10
        while steady < 10 { try? await Task.sleep(for: .seconds(0.2)); steady = Self.isOpenDuo ? steady + 1 : 0 }
        for listed in Self.store ? Picture.store : Picture.all where listed.device.rawValue == device && (only.isEmpty || only.contains(listed.id) || only.contains(String(listed.id.prefix(1)))) {
            let p: Picture
            do { p = try listed.with(changes) } catch {
                try! Data(((error as? Picture.BadChange)?.message ?? "\(error)").utf8).write(to: out.appendingPathComponent("error"), options: .atomic)
                return
            }
            FixedClock.now = p.now
            SampleServer.show(p.sample)
            await draw(p, self)
        }
        try! Data().write(to: out.appendingPathComponent("done-\(device)"))
    }

    /// `bin/ui-board` has made this window the size of an open iPhone Duo's screen, with the bars it
    /// usually has: now and then it starts with others, which would move everything by a few points.
    private static var isOpenDuo: Bool {
        #if os(iOS)
        UIApplication.shared.connectedScenes.contains {
            guard let window = ($0 as? UIWindowScene)?.windows.first else { return false }
            return window.bounds.width == 669 && window.safeAreaInsets == UIEdgeInsets(top: 20, left: 0, bottom: 20, right: 0)
        }
        #else
        false
        #endif
    }

    /// Shows the real app, and waits while `bin/ui-board` takes the simulator's screenshot.
    /// `needs`: the API's files that the screen shows, such as "2026-06-22.json", to wait for first.
    func photograph(_ id: String, settle: Double = 0.7, needs: [String] = [], _ view: some View) async {
        // Empty first, so nothing carries over from the last one, such as an open sheet.
        stage = nil
        try? await Task.sleep(for: .seconds(0.3))
        count += 1
        stage = AnyView(view)
        try? await Task.sleep(for: .seconds(settle))
        guard await loaded(needs) else {
            try! Data("\(id) never asked for all of \(needs.joined(separator: ", ")).".utf8).write(to: out.appendingPathComponent("error"), options: .atomic)
            return
        }
        let ready = out.appendingPathComponent("\(Self.file(id)).ready")
        // Which simulator, and the date and time for its status bar.
        let clock = DateFormatter(); clock.locale = Locale(identifier: "en_US_POSIX"); clock.timeZone = sfTimeZone; clock.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSXXX"
        try! Data("\(device) \(clock.string(from: FixedClock.now))".utf8).write(to: ready, options: .atomic)
        while FileManager.default.fileExists(atPath: ready.path) { try? await Task.sleep(for: .milliseconds(30)) }
    }

    /// Waits until the app has every file, and then hasn't asked for another for a moment, so what
    /// they hold is on the screen. False if that takes over 30 seconds.
    private func loaded(_ needs: [String]) async -> Bool {
        if needs.isEmpty { return true }
        var count = -1
        for _ in 0..<40 {
            let answered = SampleServer.answered
            if answered.count == count, Set(needs).isSubset(of: answered) { return true }
            count = answered.count
            try? await Task.sleep(for: .seconds(0.75))
        }
        return false
    }

    func save(_ id: String, _ view: some View, scale: CGFloat) {
        let r = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        r.scale = scale
        try! r.uiImage!.pngData()!.write(to: out.appendingPathComponent("\(Self.file(id)).png"))
    }

    /// The App Store's IDs have a folder in them, which `bin/ui-board` makes.
    private static func file(_ id: String) -> String { id.replacingOccurrences(of: "/", with: "--") }
}

/// Imitates how the system colors a widget: it keeps only how opaque each part is, and draws the
/// parts marked `widgetAccentable` in one color and the rest in another.
@MainActor enum Tint {
    static func image(_ view: some View, scale: CGFloat, accent: UIColor, rest: UIColor = .white, byBrightness: Bool = false) -> Image {
        // The app draws everything in white where the system tints it, so with the accented parts in
        // black, a pixel's brightness is the rest's share of it.
        let r = ImageRenderer(content: view.environment(\.marksAccent, !byBrightness).environment(\.colorScheme, .dark))
        r.scale = scale
        let drawn = r.cgImage!, w = drawn.width, h = drawn.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let context = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(drawn, in: CGRect(x: 0, y: 0, width: w, height: h))
        func rgb(_ c: UIColor) -> [Double] { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0; c.getRed(&r, green: &g, blue: &b, alpha: nil); return [r, g, b] }
        let a = rgb(accent), b = rgb(rest)
        for i in stride(from: 0, to: px.count, by: 4) {
            let brightness = (0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])) / 255
            // On the lock screen, darker colors are fainter.
            let total = byBrightness ? brightness : Double(px[i + 3]) / 255, plain = min(brightness, total)
            for c in 0..<3 { px[i + c] = UInt8(((a[c] * (total - plain) + b[c] * plain) * 255).rounded()) }
            px[i + 3] = UInt8((total * 255).rounded())
        }
        let image = px.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        }
        return Image(decorative: image, scale: scale)
    }
}
