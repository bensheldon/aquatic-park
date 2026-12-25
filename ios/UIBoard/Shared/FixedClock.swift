import SwiftUI
import WidgetKit

// The app's files are compiled into this app's module, and Swift prefers a module's own declarations
// to a framework's. So these stand in for Apple's in the real views, without changing the views.

/// The time every picture is drawn at.
enum FixedClock {
    /// Thursday, June 18, 2026 at 2:10 pm in San Francisco. All of the board uses it.
    static let board = Date(timeIntervalSince1970: 1_781_817_000)
    /// Friday, December 25, 2026 at 9:26:47 am, the time printed on the App Store's webcam picture.
    static let webcam = Date(timeIntervalSince1970: 1_798_219_607)
    /// `Studio` sets it to each picture's own time.
    nonisolated(unsafe) static var now = board
}

extension Date {
    init() { self = FixedClock.now }
    init(timeIntervalSinceNow s: TimeInterval) { self = FixedClock.now.addingTimeInterval(s) }
    static var now: Date { FixedClock.now }
}

/// Always at the fixed time. Apple's gives its content the real time.
struct TimelineView<Content: View>: View {
    private let content: (FixedMoment) -> Content
    init(_ schedule: PeriodicTimelineSchedule, @ViewBuilder content: @escaping (FixedMoment) -> Content) { self.content = content }
    var body: some View { content(FixedMoment()) }
}
struct FixedMoment { var date = FixedClock.now }

private struct FamilyKey: EnvironmentKey { static let defaultValue = WidgetFamily.accessoryRectangular }
private struct MarksAccentKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Apple's can only be read, so a view drawn outside a widget couldn't be told its size.
    var widgetFamily: WidgetFamily {
        get { self[FamilyKey.self] }
        set { self[FamilyKey.self] = newValue }
    }
    /// Draws what the system would tint in black, to tell it apart from the rest (see `Tint`).
    var marksAccent: Bool {
        get { self[MarksAccentKey.self] }
        set { self[MarksAccentKey.self] = newValue }
    }
}

private struct Accentable: ViewModifier {
    @Environment(\.marksAccent) private var marks
    func body(content: Content) -> some View { content.colorMultiply(marks ? .black : .white) }
}

extension View {
    func widgetAccentable() -> some View { modifier(Accentable()) }
}
