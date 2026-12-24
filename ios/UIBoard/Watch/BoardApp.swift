import SwiftUI
import WidgetKit

@main
struct BoardApp: App {
    @State private var studio = Studio()
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.black.ignoresSafeArea()
                studio.stage.id(studio.count)
            }
            .task { await studio.run(Self.draw) }
        }
    }

    private static func draw(_ p: Picture, _ studio: Studio) async {
        switch p.drawing {
        case .watchPage(let page, let alwaysOn):
            UserDefaults.standard.set(page, forKey: "page")
            UserDefaults.standard.set(p.scrub, forKey: "scrubHours")
            await studio.photograph(p.id, settle: 1.2, 
                // The watch shows the real time, so the sample's takes its place.
                WatchView()._statusBarHidden().overlay(alignment: .topTrailing) { clock(small: p.device == .watch40).ignoresSafeArea() }
                    .environment(\.isLuminanceReduced, alwaysOn).opacity(alwaysOn ? dimmed : 1))
        case .complication(let kind, let look):
            studio.save(p.id, complication(kind, look, p), scale: 2)
        default: break
        }
    }

    private static func clock(small: Bool) -> some View {
        Text("2:10").font(.system(size: small ? 16 : 18, weight: .medium)).padding(EdgeInsets(top: small ? 7 : 13, leading: 0, bottom: 0, trailing: small ? 13 : 19))
    }

    /// About how bright the always-on display is.
    private static let dimmed = 0.6

    private static func complication(_ kind: Complication, _ look: Look, _ p: Picture) -> some View {
        let small = p.device == .watch40, tinted = look == .tinted || look == .tintedAlwaysOn, alwaysOn = look == .alwaysOn || look == .tintedAlwaysOn
        let circle: CGFloat = small ? 42 : 50
        let moment = WatchMoment(at: FixedClock.now, feeds: p.sample.feeds)
        let view = Group {
            switch kind {
            case .wide: WideView(moment: moment, fahrenheit: true).frame(width: small ? 150 : 179, height: small ? 58 : 76)
            case .current: RoundView(moment: moment).frame(width: circle, height: circle)
            case .waterAir: WaterAirView(glance: moment.glance).frame(width: circle, height: circle)
            }
        }
        .environment(\.widgetRenderingMode, tinted ? .accented : .fullColor)
        .environment(\.isLuminanceReduced, alwaysOn)
        return Group {
            if tinted { Tint.image(view, scale: 2, accent: UIColor(red: 0.38, green: 0.68, blue: 0.95, alpha: 1)) } else { view }
        }
        .opacity(alwaysOn ? dimmed : 1).padding(8).background(.black)
    }
}
