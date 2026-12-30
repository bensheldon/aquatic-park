import SwiftUI
import WebKit
import WidgetKit

/// Stands in for WebKit's, so the webcam's video never loads and its still shows.
class WKWebView: WebKit.WKWebView {
    override func load(_ request: URLRequest) -> WKNavigation? { nil }
}

@main
struct BoardApp: App {
    @State private var studio = Studio()
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.black.ignoresSafeArea()
                studio.stage.id(studio.count)
            }
            .preferredColorScheme(.dark)
            .task {
                UIView.setAnimationsEnabled(false)
                SampleServer.still = Studio.store ? StoreArt.webcam : Self.still
                await studio.run(Self.draw)
            }
        }
    }

    /// A plain sky and sea in place of the webcam.
    private static var still: Data {
        let size = CGSize(width: 480, height: 360)
        return UIGraphicsImageRenderer(size: size).pngData { ctx in
            UIColor(red: 0.55, green: 0.68, blue: 0.80, alpha: 1).setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.20, green: 0.35, blue: 0.42, alpha: 1).setFill(); ctx.fill(CGRect(x: 0, y: 170, width: 480, height: 190))
        }
    }

    private static func draw(_ p: Picture, _ studio: Studio) async {
        switch p.drawing {
        case .screen(let s): await screen(s, p, studio)
        case .home(let size, let look): studio.save(p.id, home(size, look, p), scale: 3)
        case .lock(let size): studio.save(p.id, lock(size, p), scale: 3)
        case .activity(let shape, let time, let label): studio.save(p.id, activity(shape, time, label ?? p.swimName, p), scale: 3)
        case .widgets: studio.save(p.id, widgets(p), scale: 3)
        case .watchPage, .complication: break
        }
    }

    // MARK: - Screens

    private static func swim(_ p: Picture) -> Schedule { Schedule(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, label: p.swimName,
                                       start: FixedClock.now + 17.0 / 6 * 3600 - 10.5 * 3600 + 86400, weekdays: p.swimDays, hoursBefore: [2, 10], nowHours: [2]) }
    private static var evening: Schedule { Schedule(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, label: "", start: FixedClock.now + 17.0 / 6 * 3600) }
    /// It started 40 minutes ago.
    private static var started: Schedule { Schedule(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, label: "Lunch swim", start: FixedClock.now - 40 * 60, hoursBefore: []) }

    /// The swim whose editor is open, or was left with an unsaved edit.
    private static func drafts(_ s: Screen, _ p: Picture) -> ScheduleDrafts {
        var drafts = ScheduleDrafts()
        if s == .editSchedule && p.isWide || s == .unsavedSchedule { drafts.open(swim(p)) }
        if s == .unsavedSchedule, var draft = drafts.open {
            draft.schedule.label = "Sunrise swim"
            drafts.update(draft)
            drafts.open(evening)
        }
        return drafts
    }

    private static func screen(_ s: Screen, _ p: Picture, _ studio: Studio) async {
        let d = UserDefaults.standard
        d.set(p.scrub, forKey: "scrubHours")
        let tab = switch s { case .current: "current"; case .water: "water"; case .bay: "bay"; case .schedule, .unsavedSchedule, .startedSwim, .clearedSwim, .noSchedules, .newSchedule, .editSchedule: "schedule"; default: "live" }
        d.set(tab, forKey: "startTab")
        // The height the app measures on an iPad. The board's first pictures would measure a smaller one.
        if [.iPadMini, .iPadMiniRotated, .iPad13].contains(p.device) { BackToNowBar.measured = 77 }
        // The iPhones' pictures have no station open.
        d.set(p.isWide ? "SAMPLE2" : nil, forKey: "baySelect")
        BoardFold.onScreen = p.device == .duo ? BoardFold.duo : nil
        await turned(p.device)
        let hasStarted = s == .startedSwim || s == .clearedSwim
        // Or the schedules of the picture before would come back.
        AppGroup.defaults.removeObject(forKey: ScheduleSync.key)
        Schedules.save(s == .noSchedules ? [] : [swim(p), evening] + (hasStarted ? [started] : []))
        // The board has no Live Activities, so one that the app asked for looks cleared.
        ScheduleActivities.allowed = { hasStarted }
        var log = ScheduleActivityLog()
        if s == .clearedSwim { log.requested(SchedulePlanner.alerts(ScheduleOccurrence(session: started, start: started.start)), now: FixedClock.now) }
        log.save()
        // The files with the conditions of the listed swims that are too far ahead for v1/latest.json.
        let swims = ScheduleOccurrence.list(Schedules.load(), now: FixedClock.now, days: ScheduleView.listDays)
        let days = p.sample.data == .online ? DayFeed.needed(for: swims.map(\.start), latest: p.sample.feeds).map { "\($0).json" } : []
        let store = DashboardStore()
        let app = DashboardView(store: store, schedules: ScheduleStore(cloud: nil), drafts: drafts(s, p))
        switch s {
        case .liveSummary:
            let time = Binding.constant(Optional(FixedClock.now + p.scrub * 3600))
            await store.refresh()
            await studio.photograph(p.id, VStack {
                ConditionsSummaryView(store: store, now: FixedClock.now, picked: time).padding(.horizontal, 16)
                Spacer()
                ConditionsSummaryView(store: store, now: FixedClock.now, part: .dial, picked: time)
            })
        case .newSchedule:
            await studio.photograph(p.id, settle: 1.5, needs: days, app.sheet(isPresented: .constant(true)) {
                ScheduleEditor(draft: .constant(ScheduleDraft(Schedule(start: ScheduleView.defaultStart()))), isNew: true, onSave: {}, onCancel: {}, onDelete: {})
            })
        case .editSchedule where !p.isWide:
            await studio.photograph(p.id, settle: 1.5, needs: days, app.sheet(isPresented: .constant(true)) {
                ScheduleEditor(draft: .constant(ScheduleDraft(swim(p))), isNew: false, onSave: {}, onCancel: {}, onDelete: {})
            })
        case .sources:
            await studio.photograph(p.id, settle: 1.5, app.sheet(isPresented: .constant(true)) { SourcesView(store: store) })
        case .loadingDay:
            let today = PickerDays.day(of: FixedClock.now), day = { PickerDays.all(today: today)[$0 + 2] }
            await studio.photograph(p.id, VStack {
                DayPicker(today: today, selected: day(5), loading: true, available: today...day(5), pick: { _ in })
                Spacer()
            })
        case .bay:
            // It fetches the stations.
            await studio.photograph(p.id, settle: 1.5, app)
        case .schedule, .editSchedule, .unsavedSchedule, .startedSwim, .clearedSwim:
            // It fetches the days further ahead.
            await studio.photograph(p.id, settle: 1.5, needs: days, app)
        default:
            await studio.photograph(p.id, app)
        }
    }

    /// Waits until `bin/ui-board` has turned the iPad for a rotated picture.
    private static func turned(_ device: Device) async {
        guard device == .iPadMiniRotated, let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        for _ in 0..<150 where !scene.effectiveGeometry.interfaceOrientation.isLandscape { try? await Task.sleep(for: .seconds(0.1)) }
    }

    // MARK: - Widgets

    private static func entry(_ p: Picture) -> ConditionsEntry {
        let feeds = p.sample.feeds, now = FixedClock.now
        return ConditionsEntry(date: now, glance: Glance(at: now, feeds: feeds), fahrenheit: true, tide: ConditionsEntry.tide(feeds.tide, at: now))
    }

    @ViewBuilder private static func home(_ size: HomeSize, _ look: Look, _ p: Picture) -> some View {
        // iPadOS lays an iPad mini's widgets out at this size, then shows them smaller.
        let mini = p.device == .iPadMini, small = p.device == .smallPhone || mini, height: CGFloat = mini ? 141 : small ? 148 : 170
        let width: CGFloat = size == .small ? height : mini ? 305.5 : small ? 321 : 364
        let view = ConditionsWidgetView(entry: entry(p)).padding(16).frame(width: width, height: height)
            .environment(\.widgetFamily, size == .small ? .systemSmall : .systemMedium)
            .environment(\.widgetRenderingMode, look == .color ? .fullColor : .accented)
        let shape = RoundedRectangle(cornerRadius: small ? 20 : 24, style: .continuous)
        if look == .color {
            view.background(.black).clipShape(shape)
        } else {
            let tint = UIColor(red: 0.62, green: 0.78, blue: 1, alpha: 1)
            Tint.image(view, scale: 3, accent: tint, rest: tint).background(Color(red: 0.07, green: 0.10, blue: 0.16)).clipShape(shape)
        }
    }

    /// Stands in for a wallpaper.
    private static let wallpaper = LinearGradient(colors: [Color(red: 0.16, green: 0.27, blue: 0.36), Color(red: 0.10, green: 0.17, blue: 0.25)], startPoint: .top, endPoint: .bottom)

    private static func lock(_ size: LockSize, _ p: Picture) -> some View {
        lockWidget(size, p).padding(14).background(wallpaper)
    }

    private static func lockWidget(_ size: LockSize, _ p: Picture) -> some View {
        let small = p.device == .smallPhone
        let (family, w, h): (WidgetFamily, CGFloat, CGFloat) = switch size {
        case .circular: (.accessoryCircular, small ? 72 : 76, small ? 72 : 76)
        case .rectangular: (.accessoryRectangular, small ? 160 : 172, small ? 72 : 76)
        case .inline: (.accessoryInline, small ? 225 : 257, 26)
        }
        let view = ConditionsWidgetView(entry: entry(p)).frame(width: w, height: h)
            .font(size == .inline ? .system(size: 17, weight: .medium) : nil)
            .environment(\.widgetFamily, family).environment(\.widgetRenderingMode, .vibrant)
        return Tint.image(view, scale: 3, accent: .white, byBrightness: true)
            .background { if size == .circular { Circle().fill(.black.opacity(0.22)) } }
    }

    // MARK: - App Store

    /// The widgets and a Live Activity on one screen.
    private static func widgets(_ p: Picture) -> some View {
        let size = UIScreen.main.bounds.size
        return VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text("The conditions at a glance").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.primary)
                Text("Home and lock screen widgets, and Live Activities").font(.system(size: 15)).foregroundStyle(Palette.primary.opacity(0.75))
            }
            .padding(.bottom, 12)
            home(.medium, .color, p)
            HStack(spacing: 14) {
                home(.small, .color, p)
                VStack(alignment: .leading, spacing: 18) { lockWidget(.circular, p); lockWidget(.rectangular, p) }
            }
            activityCard(.now, "Afternoon swim", p, width: 364)
            activityCard(.scheduled, "Evening swim", p, width: 364)
        }
        // Drawn for the medium iPhone's width.
        .scaleEffect(size.width / 402)
        .frame(width: size.width, height: size.height).background(wallpaper)
    }

    // MARK: - Live Activities

    private typealias Parts = (parts: ActivityConfiguration<SwimActivityAttributes>, context: ActivityViewContext<SwimActivityAttributes>)

    private static func activityParts(_ time: ActivityTime, _ label: String, _ p: Picture) -> Parts {
        let now = FixedClock.now, feeds = time == .tooFarAhead ? ParsedFeeds() : p.sample.feeds
        let start = time == .started ? now - 1200 : now + (time == .now ? 5.0 / 6 : 17.0 / 6) * 3600
        // What the app gives a Live Activity: the conditions now, or those at the start.
        let at = time == .now || time == .started ? now : start
        let state = ScheduleConditions(Glance(at: at, feeds: feeds, now: now), fahrenheit: true, statusDate: feeds.cityStatusDate)
        let context = ActivityViewContext(attributes: SwimActivityAttributes(occurrenceID: p.id, label: label, start: start, current: time == .now), state: state)
        return (ScheduleLiveActivity().body as! ActivityConfiguration<SwimActivityAttributes>, context)
    }

    /// The Live Activity on the lock screen.
    private static func activityCard(_ time: ActivityTime, _ label: String, _ p: Picture, width: CGFloat) -> some View {
        let (parts, context) = activityParts(time, label, p)
        return parts.lockScreen(context).frame(width: width)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder private static func activity(_ shape: ActivityShape, _ time: ActivityTime, _ label: String, _ p: Picture) -> some View {
        let (parts, context) = activityParts(time, label, p)
        switch shape {
        case .lockScreen: activityCard(time, label, p, width: p.device == .smallPhone ? 359 : 412).padding(14).background(wallpaper)
        case .compact: parts.island(context).compact.padding(14).background(wallpaper)
        case .minimal: parts.island(context).minimal.padding(14).background(wallpaper)
        case .expanded: parts.island(context).expanded.padding(14).background(wallpaper)
        }
    }
}
