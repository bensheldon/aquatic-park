import Foundation

/// The parts of the app that the board groups its pictures by, in the board's order.
enum Surface: String, CaseIterable {
    case screens = "iPhone screens", wide = "iPad and iPhone Duo screens", home = "Home screen widgets", lock = "Lock screen widgets"
    case activities = "Live Activities", watchApp = "Watch app", complications = "Watch complications"
}

enum Device: String {
    case smallPhone, mediumPhone, largePhone, watch40, watch45, iPadMini, iPadMiniRotated, iPad13
    /// An open iPhone Duo: a window of its size, with a fold drawn into the layout (see `BoardFold`).
    case duo
}

/// How the system draws a widget or complication.
enum Look: String { case color = "Full color", tinted = "Tinted", alwaysOn = "Always-on", tintedAlwaysOn = "Tinted, always-on" }

enum Screen { case live, liveSummary, current, water, bay, schedule, startedSwim, clearedSwim, noSchedules, newSchedule, editSchedule, unsavedSchedule, sources, loadingDay }
enum HomeSize { case small, medium }
enum LockSize { case circular, rectangular, inline }
enum ActivityShape { case lockScreen, compact, expanded, minimal }
enum ActivityTime { case now, scheduled, started, tooFarAhead }
enum Complication { case wide, current, waterAir }

/// What to draw.
enum Drawing {
    /// The real app, photographed in the simulator.
    case screen(Screen)
    case home(HomeSize, Look = .color)
    case lock(LockSize)
    case activity(ActivityShape, ActivityTime, label: String? = nil)
    /// The widgets and a Live Activity together, for the App Store.
    case widgets
    /// The real watch app's page, photographed in the simulator.
    case watchPage(Int, alwaysOn: Bool = false)
    case complication(Complication, Look = .color)
}

/// One picture on the board.
struct Picture {
    /// What people call it, such as "W3". Never change it or use it again for something else.
    var id: String
    var name: String
    var device: Device
    var drawing: Drawing
    var sample = Sample()
    /// Hours from now that the charts are scrubbed to.
    var scrub = 0.0
    /// When it is in the picture.
    var now = FixedClock.board
    /// The sample schedule's name and weekdays (1 is Sunday).
    var swimName = "Morning swim", swimDays: Set<Int> = [2, 4, 6]

    init(_ id: String, _ name: String, _ device: Device, _ drawing: Drawing, _ sample: Sample = Sample(), scrub: Double = 0, now: Date = FixedClock.board) {
        self.id = id; self.name = name; self.device = device; self.drawing = drawing; self.sample = sample; self.scrub = scrub; self.now = now
    }

    struct BadChange: Error { var message: String }

    /// A copy with some things changed, for `bin/ui-board --try`: `changes` are like "current=slack".
    func with(_ changes: [String]) throws -> Picture {
        var p = self
        func pick<T: CaseIterable>(_ key: String, _ value: String, _ all: T.Type) throws -> T {
            guard let found = all.allCases.first(where: { "\($0)".lowercased() == value.lowercased() }) else {
                throw BadChange(message: "\(key) can be: \(all.allCases.map { "\($0)" }.joined(separator: ", ")).")
            }
            return found
        }
        for change in changes {
            let parts = change.split(separator: "=", maxSplits: 1).map(String.init), value = parts.count == 2 ? parts[1] : ""
            switch parts.first {
            case "current": p.sample.current = try pick("current", value, Sample.Current.self)
            case "water": p.sample.water = try pick("water", value, Sample.Water.self)
            case "beach": p.sample.beach = try pick("beach", value, Sample.Beach.self)
            case "air": p.sample.air = try pick("air", value, Sample.Air.self)
            case "advisory": p.sample.advisory = try pick("advisory", value, Sample.Advisory.self)
            case "wind": p.sample.wind = try pick("wind", value, Sample.Wind.self)
            case "data": p.sample.data = try pick("data", value, Sample.Data.self)
            case "scrub":
                guard let hours = Double(value) else { throw BadChange(message: "scrub is a number of hours, such as 6.") }
                p.scrub = hours
            case "name": p.swimName = value
            case "days":
                p.swimDays = Set(value.split(separator: ",").compactMap { Int($0) }.filter { (1...7).contains($0) })
                if p.swimDays.isEmpty { throw BadChange(message: "days are numbers from 1 (Sunday) to 7, such as 2,4,6.") }
            default: throw BadChange(message: "Can't change \(change). Use current, water, beach, air, advisory, wind, data, scrub, name or days.")
            }
        }
        return p
    }

    /// Every picture, in the board's order. To add one, give it the next unused number for its letter:
    /// S screens, W home screen widgets, L lock screen widgets, A Live Activities, P watch app pages,
    /// C complications. To remove one, delete its line and leave a gap in the numbers.
    static let all: [Picture] = [
        // iPhone screens
        .init("S1", "Live", .largePhone, .screen(.live)),
        .init("S2", "Live, small iPhone", .smallPhone, .screen(.live)),
        .init("S3", "Live, sewage discharge", .largePhone, .screen(.live), Sample(beach: .discharge)),
        .init("S4", "Live, offline", .largePhone, .screen(.live), Sample(data: .offline)),
        .init("S5", "Live, no data", .largePhone, .screen(.live), Sample(data: .none)),
        .init("S6", "Live summary, scrubbed ahead", .largePhone, .screen(.liveSummary), scrub: 6),
        .init("S7", "Current, building ebb", .largePhone, .screen(.current)),
        .init("S8", "Current, building ebb, small iPhone", .smallPhone, .screen(.current)),
        .init("S9", "Current, max flood", .largePhone, .screen(.current), Sample(current: .maxFlood)),
        .init("S10", "Current, dying flood", .largePhone, .screen(.current), Sample(current: .dyingFlood)),
        .init("S11", "Current, slack", .largePhone, .screen(.current), Sample(current: .slack)),
        .init("S12", "Current, scrubbed ahead", .largePhone, .screen(.current), scrub: 6),
        .init("S13", "Weather and water", .largePhone, .screen(.water)),
        .init("S14", "Weather and water, small iPhone", .smallPhone, .screen(.water)),
        .init("S15", "Weather and water, poor water", .largePhone, .screen(.water), Sample(water: .poor)),
        .init("S16", "Weather and water, old sample", .largePhone, .screen(.water), Sample(water: .old)),
        .init("S17", "Weather and water, no sample", .largePhone, .screen(.water), Sample(water: .none, beach: .none)),
        .init("S18", "Weather and water, posted", .largePhone, .screen(.water), Sample(beach: .posted)),
        .init("S19", "Weather and water, sewage discharge", .largePhone, .screen(.water), Sample(beach: .discharge)),
        .init("S20", "Weather and water, sewage discharge, small iPhone", .smallPhone, .screen(.water), Sample(beach: .discharge)),
        .init("S21", "Weather and water, closed", .largePhone, .screen(.water), Sample(beach: .closed)),
        .init("S22", "Weather and water, moderate air", .largePhone, .screen(.water), Sample(air: .moderate)),
        .init("S23", "Weather and water, unhealthy air", .largePhone, .screen(.water), Sample(air: .unhealthy)),
        .init("S24", "Weather and water, scrubbed ahead", .largePhone, .screen(.water), scrub: 6),
        .init("S25", "Bay", .largePhone, .screen(.bay)),
        .init("S26", "Bay, small iPhone", .smallPhone, .screen(.bay)),
        .init("S27", "Bay, scrubbed ahead", .largePhone, .screen(.bay), scrub: 6),
        .init("S28", "Schedule", .largePhone, .screen(.schedule)),
        .init("S29", "Schedule, small iPhone", .smallPhone, .screen(.schedule)),
        .init("S30", "Schedule, sewage discharge", .largePhone, .screen(.schedule), Sample(beach: .discharge)),
        .init("S31", "Schedule, none yet", .largePhone, .screen(.noSchedules)),
        .init("S32", "Add schedule", .largePhone, .screen(.newSchedule)),
        .init("S33", "Edit schedule", .largePhone, .screen(.editSchedule)),
        .init("S34", "Edit schedule, small iPhone", .smallPhone, .screen(.editSchedule)),
        .init("S35", "Data sources", .largePhone, .screen(.sources)),
        .init("S36", "Current, building flood, scrubbed ahead, small iPhone", .smallPhone, .screen(.current), scrub: 6),
        .init("S37", "Weather and water, posted, scrubbed ahead, small iPhone", .smallPhone, .screen(.water), Sample(beach: .posted), scrub: 6),
        .init("S38", "Current, scrubbed back", .largePhone, .screen(.current), scrub: -6),
        .init("S39", "Current, another day", .largePhone, .screen(.current), scrub: 48),
        .init("S40", "Weather and water, another day, small iPhone", .smallPhone, .screen(.water), scrub: 48),
        .init("S41", "Day picker, a day loading", .largePhone, .screen(.loadingDay)),
        .init("S42", "Day picker, a day loading, small iPhone", .smallPhone, .screen(.loadingDay)),
        .init("S43", "Schedule, a swim has started", .largePhone, .screen(.startedSwim)),
        .init("S44", "Schedule, a swim has started, its Live Activity cleared", .largePhone, .screen(.clearedSwim)),
        .init("S45", "Schedule, a swim has started, its Live Activity cleared, small iPhone", .smallPhone, .screen(.clearedSwim)),
        .init("S46", "Current, low tide below 0 ft", .largePhone, .screen(.current), Sample(lowTides: [-1.4, 2.4])),
        .init("S47", "Current, low tide below 0 ft, small iPhone", .smallPhone, .screen(.current), Sample(lowTides: [-1.4, 2.4])),
        .init("S48", "Weather and water, same-day samples, Surfrider's higher", .largePhone, .screen(.water), Sample(water: .sameDay)),
        .init("S49", "Schedule, same-day samples, Surfrider's higher", .largePhone, .screen(.schedule), Sample(water: .sameDay)),
        .init("S50", "Live, same-day samples, Surfrider's higher", .largePhone, .screen(.live), Sample(water: .sameDay)),
        .init("S77", "Live, small craft advisory", .largePhone, .screen(.live), Sample(advisory: .now)),
        .init("S78", "Live summary, small craft advisory later, small iPhone", .smallPhone, .screen(.liveSummary), Sample(advisory: .later)),
        .init("S79", "Live summary, small craft advisory tomorrow", .largePhone, .screen(.liveSummary), Sample(advisory: .tomorrow)),
        .init("S80", "Weather and water, small craft advisory", .largePhone, .screen(.water), Sample(advisory: .now)),
        .init("S81", "Weather and water, small craft advisory later", .largePhone, .screen(.water), Sample(advisory: .later)),
        .init("S82", "Weather and water, small craft advisory tomorrow, small iPhone", .smallPhone, .screen(.water), Sample(advisory: .tomorrow)),
        .init("S83", "Weather and water, small craft advisory and posted, small iPhone", .smallPhone, .screen(.water), Sample(beach: .posted, advisory: .now)),
        .init("S84", "Weather and water, small craft advisory and posted, scrubbed ahead, small iPhone", .smallPhone, .screen(.water), Sample(beach: .posted, advisory: .tomorrow), scrub: 6),
        .init("S89", "Live summary, gusts, small iPhone", .smallPhone, .screen(.liveSummary), Sample(wind: .gusty)),
        .init("S90", "Live summary, strong gusts, small craft advisory and sewage discharge, small iPhone", .smallPhone, .screen(.liveSummary), Sample(beach: .discharge, advisory: .now, wind: .strong)),
        .init("S91", "Live, strong gusts and small craft advisory", .largePhone, .screen(.live), Sample(advisory: .now, wind: .strong)),
        .init("S92", "Weather and water, gusts", .largePhone, .screen(.water), Sample(wind: .gusty)),
        .init("S93", "Weather and water, gusts barely above the wind, small iPhone", .smallPhone, .screen(.water), Sample(wind: .barely)),
        .init("S94", "Weather and water, strong gusts, small craft advisory and posted, small iPhone", .smallPhone, .screen(.water), Sample(beach: .posted, advisory: .now, wind: .strong)),

        // iPad and iPhone Duo screens
        .init("S51", "Live, iPad mini", .iPadMini, .screen(.live)),
        .init("S52", "Current, iPad mini", .iPadMini, .screen(.current)),
        .init("S53", "Weather and water, iPad mini", .iPadMini, .screen(.water)),
        .init("S54", "Bay, iPad mini", .iPadMini, .screen(.bay)),
        .init("S55", "Schedule, iPad mini", .iPadMini, .screen(.editSchedule)),
        .init("S56", "Live, iPad mini, rotated", .iPadMiniRotated, .screen(.live)),
        .init("S57", "Current, iPad mini, rotated", .iPadMiniRotated, .screen(.current)),
        .init("S58", "Weather and water, iPad mini, rotated", .iPadMiniRotated, .screen(.water)),
        .init("S59", "Bay, iPad mini, rotated", .iPadMiniRotated, .screen(.bay)),
        .init("S60", "Schedule, iPad mini, rotated", .iPadMiniRotated, .screen(.editSchedule)),
        .init("S61", "Live, 13-inch iPad", .iPad13, .screen(.live)),
        .init("S62", "Current, 13-inch iPad", .iPad13, .screen(.current)),
        .init("S63", "Weather and water, 13-inch iPad", .iPad13, .screen(.water)),
        .init("S64", "Bay, 13-inch iPad", .iPad13, .screen(.bay)),
        .init("S65", "Schedule, 13-inch iPad", .iPad13, .screen(.editSchedule)),
        .init("S66", "Live, open iPhone Duo", .duo, .screen(.live)),
        .init("S67", "Current, open iPhone Duo", .duo, .screen(.current)),
        .init("S68", "Weather and water, open iPhone Duo", .duo, .screen(.water)),
        .init("S69", "Bay, open iPhone Duo", .duo, .screen(.bay)),
        .init("S70", "Schedule, open iPhone Duo", .duo, .screen(.editSchedule)),
        .init("S71", "Current, scrubbed ahead, iPad mini, rotated", .iPadMiniRotated, .screen(.current), scrub: 6),
        .init("S72", "Weather and water, scrubbed ahead, open iPhone Duo", .duo, .screen(.water), scrub: 6),
        .init("S73", "Weather and water, sewage discharge, iPad mini, rotated", .iPadMiniRotated, .screen(.water), Sample(beach: .discharge)),
        .init("S74", "Schedule, an unsaved edit of another swim, iPad mini", .iPadMini, .screen(.unsavedSchedule)),
        .init("S75", "Schedule, no editor open, iPad mini", .iPadMini, .screen(.schedule)),
        // The longest current label in the tab bar.
        .init("S76", "Live, max flood, iPad mini", .iPadMini, .screen(.live), Sample(current: .maxFlood)),
        .init("S85", "Current, small craft advisory, iPad mini", .iPadMini, .screen(.current), Sample(advisory: .now)),
        .init("S86", "Weather and water, small craft advisory and sewage discharge, iPad mini, rotated", .iPadMiniRotated, .screen(.water), Sample(beach: .discharge, advisory: .now)),
        .init("S87", "Current, small craft advisory tomorrow and posted, open iPhone Duo", .duo, .screen(.current), Sample(beach: .posted, advisory: .tomorrow)),
        .init("S88", "Weather and water, small craft advisory, iPad mini", .iPadMini, .screen(.water), Sample(advisory: .now)),
        .init("S95", "Live, strong gusts and small craft advisory, iPad mini", .iPadMini, .screen(.live), Sample(advisory: .now, wind: .strong)),
        .init("S96", "Weather and water, strong gusts, small craft advisory and posted, iPad mini", .iPadMini, .screen(.water), Sample(beach: .posted, advisory: .now, wind: .strong)),
        .init("S97", "Weather and water, strong gusts, small craft advisory and sewage discharge, iPad mini, rotated", .iPadMiniRotated, .screen(.water), Sample(beach: .discharge, advisory: .now, wind: .strong)),
        .init("S98", "Current, strong gusts, small craft advisory and posted, open iPhone Duo", .duo, .screen(.current), Sample(beach: .posted, advisory: .now, wind: .strong)),
        .init("S99", "Weather and water, strong gusts, small craft advisory and posted, open iPhone Duo", .duo, .screen(.water), Sample(beach: .posted, advisory: .now, wind: .strong)),
        .init("S100", "Current, strong gusts and small craft advisory, iPad mini, rotated", .iPadMiniRotated, .screen(.current), Sample(advisory: .now, wind: .strong)),

        // Home screen widgets
        .init("W1", "Small widget, building ebb", .largePhone, .home(.small)),
        .init("W2", "Small widget, max flood", .largePhone, .home(.small), Sample(current: .maxFlood)),
        .init("W3", "Small widget, sewage discharge", .largePhone, .home(.small), Sample(beach: .discharge)),
        .init("W4", "Small widget, posted", .largePhone, .home(.small), Sample(beach: .posted)),
        .init("W5", "Small widget, dying flood", .largePhone, .home(.small), Sample(current: .dyingFlood)),
        .init("W6", "Small widget, slack", .largePhone, .home(.small), Sample(current: .slack)),
        .init("W7", "Small widget, poor water", .largePhone, .home(.small), Sample(water: .poor)),
        .init("W8", "Small widget, old sample", .largePhone, .home(.small), Sample(water: .old)),
        .init("W9", "Small widget, no sample", .largePhone, .home(.small), Sample(water: .none, beach: .none)),
        .init("W10", "Small widget, no status", .largePhone, .home(.small), Sample(beach: .none)),
        .init("W11", "Small widget, unhealthy air", .largePhone, .home(.small), Sample(air: .unhealthy)),
        .init("W12", "Small widget, no data", .largePhone, .home(.small), Sample(data: .none)),
        .init("W13", "Small widget, tinted", .largePhone, .home(.small, .tinted)),
        .init("W14", "Small widget, tinted, sewage discharge", .largePhone, .home(.small, .tinted), Sample(beach: .discharge)),
        .init("W15", "Small widget, small iPhone", .smallPhone, .home(.small)),
        .init("W16", "Small widget, small iPhone, sewage discharge", .smallPhone, .home(.small), Sample(beach: .discharge)),
        .init("W17", "Medium widget, building ebb", .largePhone, .home(.medium)),
        .init("W18", "Medium widget, max flood", .largePhone, .home(.medium), Sample(current: .maxFlood)),
        .init("W19", "Medium widget, sewage discharge", .largePhone, .home(.medium), Sample(beach: .discharge)),
        .init("W20", "Medium widget, closed", .largePhone, .home(.medium), Sample(beach: .closed)),
        .init("W21", "Medium widget, poor water", .largePhone, .home(.medium), Sample(water: .poor)),
        .init("W22", "Medium widget, old sample", .largePhone, .home(.medium), Sample(water: .old)),
        .init("W23", "Medium widget, moderate air", .largePhone, .home(.medium), Sample(air: .moderate)),
        .init("W24", "Medium widget, no data", .largePhone, .home(.medium), Sample(data: .none)),
        .init("W25", "Medium widget, tinted", .largePhone, .home(.medium, .tinted)),
        .init("W26", "Medium widget, small iPhone", .smallPhone, .home(.medium)),
        .init("W27", "Medium widget, small iPhone, sewage discharge", .smallPhone, .home(.medium), Sample(beach: .discharge)),
        .init("W28", "Small widget, low tide below 0 ft", .largePhone, .home(.small), Sample(lowTides: [2.4, -1.4])),
        .init("W29", "Small widget, small iPhone, low tide below 0 ft", .smallPhone, .home(.small), Sample(lowTides: [2.4, -1.4])),
        .init("W30", "Medium widget, low tide below 0 ft", .largePhone, .home(.medium), Sample(lowTides: [2.4, -1.4])),
        .init("W31", "Medium widget, small iPhone, low tide below 0 ft", .smallPhone, .home(.medium), Sample(lowTides: [2.4, -1.4])),
        .init("W32", "Medium widget, tinted, low tide below 0 ft", .largePhone, .home(.medium, .tinted), Sample(lowTides: [2.4, -1.4])),
        .init("W33", "Medium widget, same-day samples, Surfrider's higher", .largePhone, .home(.medium), Sample(water: .sameDay)),
        .init("W34", "Small widget, same-day samples, Surfrider's higher", .largePhone, .home(.small), Sample(water: .sameDay)),
        .init("W35", "Small widget, iPad mini", .iPadMini, .home(.small)),
        .init("W36", "Small widget, iPad mini, sewage discharge", .iPadMini, .home(.small), Sample(beach: .discharge)),
        .init("W37", "Medium widget, iPad mini", .iPadMini, .home(.medium)),
        .init("W38", "Medium widget, iPad mini, sewage discharge", .iPadMini, .home(.medium), Sample(beach: .discharge)),
        .init("W39", "Medium widget, iPad mini, poor water", .iPadMini, .home(.medium), Sample(water: .poor)),
        .init("W40", "Medium widget, iPad mini, old sample", .iPadMini, .home(.medium), Sample(water: .old)),
        .init("W41", "Medium widget, iPad mini, highest count", .iPadMini, .home(.medium), Sample(water: .highest)),
        .init("W42", "Medium widget, small iPhone, highest count", .smallPhone, .home(.medium), Sample(water: .highest)),

        // Lock screen widgets
        .init("L1", "Circular, building ebb", .largePhone, .lock(.circular)),
        .init("L2", "Circular, max flood", .largePhone, .lock(.circular), Sample(current: .maxFlood)),
        .init("L3", "Circular, slack", .largePhone, .lock(.circular), Sample(current: .slack)),
        .init("L4", "Circular, sewage discharge", .largePhone, .lock(.circular), Sample(beach: .discharge)),
        .init("L5", "Circular, closed", .largePhone, .lock(.circular), Sample(beach: .closed)),
        .init("L6", "Circular, no data", .largePhone, .lock(.circular), Sample(data: .none)),
        .init("L7", "Rectangular, building ebb", .largePhone, .lock(.rectangular)),
        .init("L8", "Rectangular, dying flood", .largePhone, .lock(.rectangular), Sample(current: .dyingFlood)),
        .init("L9", "Rectangular, slack", .largePhone, .lock(.rectangular), Sample(current: .slack)),
        .init("L10", "Rectangular, sewage discharge", .largePhone, .lock(.rectangular), Sample(beach: .discharge)),
        .init("L11", "Rectangular, sewage discharge, small iPhone", .smallPhone, .lock(.rectangular), Sample(beach: .discharge)),
        .init("L12", "Rectangular, no data", .largePhone, .lock(.rectangular), Sample(data: .none)),
        .init("L16", "Rectangular, building flood, small iPhone", .smallPhone, .lock(.rectangular), Sample(current: .buildingFlood)),
        .init("L17", "Rectangular, poor water, unhealthy air", .largePhone, .lock(.rectangular), Sample(water: .poor, air: .unhealthy)),
        .init("L18", "Rectangular, old sample, small iPhone", .smallPhone, .lock(.rectangular), Sample(water: .old)),
        .init("L19", "Rectangular, posted 9 days ago, unhealthy air, small iPhone", .smallPhone, .lock(.rectangular), Sample(water: .old, beach: .posted, air: .unhealthy)),
        .init("L20", "Rectangular, same-day samples, Surfrider's higher", .largePhone, .lock(.rectangular), Sample(water: .sameDay)),
        .init("L13", "Inline, building ebb", .largePhone, .lock(.inline)),
        .init("L14", "Inline, slack", .largePhone, .lock(.inline), Sample(current: .slack)),
        .init("L15", "Inline, sewage discharge", .largePhone, .lock(.inline), Sample(beach: .discharge)),

        // Live Activities
        .init("A1", "Lock screen, now", .largePhone, .activity(.lockScreen, .now)),
        .init("A2", "Lock screen, scheduled", .largePhone, .activity(.lockScreen, .scheduled)),
        .init("A3", "Lock screen, started", .largePhone, .activity(.lockScreen, .started)),
        .init("A4", "Lock screen, too far ahead", .largePhone, .activity(.lockScreen, .tooFarAhead)),
        .init("A5", "Lock screen, now, sewage discharge", .largePhone, .activity(.lockScreen, .now), Sample(beach: .discharge)),
        .init("A6", "Lock screen, scheduled, posted", .largePhone, .activity(.lockScreen, .scheduled), Sample(beach: .posted)),
        .init("A7", "Lock screen, scheduled, sewage discharge, small iPhone", .smallPhone, .activity(.lockScreen, .scheduled), Sample(beach: .discharge)),
        .init("A8", "Lock screen, now, long name", .largePhone, .activity(.lockScreen, .now, label: "Saturday swim to the buoys with the club")),
        .init("A9", "Dynamic Island, compact", .largePhone, .activity(.compact, .now)),
        .init("A10", "Dynamic Island, minimal", .largePhone, .activity(.minimal, .now)),
        .init("A11", "Dynamic Island, now", .largePhone, .activity(.expanded, .now)),
        .init("A12", "Dynamic Island, scheduled", .largePhone, .activity(.expanded, .scheduled)),
        .init("A13", "Dynamic Island, now, sewage discharge", .largePhone, .activity(.expanded, .now), Sample(beach: .discharge)),
        .init("A14", "Lock screen, now, small craft advisory", .largePhone, .activity(.lockScreen, .now), Sample(advisory: .now)),
        .init("A15", "Lock screen, scheduled, small craft advisory, small iPhone", .smallPhone, .activity(.lockScreen, .scheduled), Sample(advisory: .now)),
        .init("A16", "Lock screen, now, small craft advisory and sewage discharge", .largePhone, .activity(.lockScreen, .now), Sample(beach: .discharge, advisory: .now)),
        .init("A17", "Dynamic Island, now, small craft advisory", .largePhone, .activity(.expanded, .now), Sample(advisory: .now)),

        // Watch app
        .init("P1", "Current page, building ebb, 45 mm", .watch45, .watchPage(0)),
        .init("P2", "Current page, building ebb, 40 mm", .watch40, .watchPage(0)),
        .init("P3", "Current page, max flood, 45 mm", .watch45, .watchPage(0), Sample(current: .maxFlood)),
        .init("P4", "Current page, slack, 45 mm", .watch45, .watchPage(0), Sample(current: .slack)),
        .init("P5", "Current page, scrubbed ahead, 45 mm", .watch45, .watchPage(0), scrub: 6),
        .init("P6", "Current page, scrubbed ahead, 40 mm", .watch40, .watchPage(0), scrub: 6),
        .init("P7", "Current page, always-on, 45 mm", .watch45, .watchPage(0, alwaysOn: true)),
        .init("P8", "Current page, no data, 45 mm", .watch45, .watchPage(0), Sample(data: .none)),
        .init("P9", "Water page, 45 mm", .watch45, .watchPage(1)),
        .init("P10", "Water page, 40 mm", .watch40, .watchPage(1)),
        .init("P11", "Water page, sewage discharge, 45 mm", .watch45, .watchPage(1), Sample(beach: .discharge)),
        .init("P12", "Water page, sewage discharge, 40 mm", .watch40, .watchPage(1), Sample(beach: .discharge)),
        .init("P13", "Water page, poor water, 45 mm", .watch45, .watchPage(1), Sample(water: .poor)),
        .init("P14", "Water page, old sample, 45 mm", .watch45, .watchPage(1), Sample(water: .old)),
        .init("P15", "Water page, unhealthy air, 45 mm", .watch45, .watchPage(1), Sample(air: .unhealthy)),
        .init("P16", "Water page, scrubbed ahead, 45 mm", .watch45, .watchPage(1), scrub: 6),
        .init("P17", "Water page, offline, 45 mm", .watch45, .watchPage(1), Sample(data: .offline)),
        .init("P18", "Current page, scrubbed back, 45 mm", .watch45, .watchPage(0), scrub: -6),
        .init("P19", "Current page, low tide below 0 ft, 45 mm", .watch45, .watchPage(0), Sample(lowTides: [2.4, -1.4])),
        .init("P20", "Current page, low tide below 0 ft, 40 mm", .watch40, .watchPage(0), Sample(lowTides: [2.4, -1.4])),
        .init("P21", "Current page, always-on, low tide below 0 ft, 45 mm", .watch45, .watchPage(0, alwaysOn: true), Sample(lowTides: [2.4, -1.4])),
        .init("P22", "Water page, same-day samples, Surfrider's higher, 45 mm", .watch45, .watchPage(1), Sample(water: .sameDay)),

        // Watch complications
        .init("C1", "Wide, building ebb, 45 mm", .watch45, .complication(.wide)),
        .init("C2", "Wide, building ebb, 40 mm", .watch40, .complication(.wide)),
        .init("C3", "Wide, max flood, 45 mm", .watch45, .complication(.wide), Sample(current: .maxFlood)),
        .init("C4", "Wide, dying flood, 45 mm", .watch45, .complication(.wide), Sample(current: .dyingFlood)),
        .init("C5", "Wide, slack, 45 mm", .watch45, .complication(.wide), Sample(current: .slack)),
        .init("C6", "Wide, no data, 45 mm", .watch45, .complication(.wide), Sample(data: .none)),
        .init("C7", "Wide, tinted, 45 mm", .watch45, .complication(.wide, .tinted)),
        .init("C8", "Wide, always-on, 45 mm", .watch45, .complication(.wide, .alwaysOn)),
        .init("C9", "Current, building ebb, 45 mm", .watch45, .complication(.current)),
        .init("C10", "Current, building ebb, 40 mm", .watch40, .complication(.current)),
        .init("C11", "Current, max flood, 45 mm", .watch45, .complication(.current), Sample(current: .maxFlood)),
        .init("C12", "Current, slack, 45 mm", .watch45, .complication(.current), Sample(current: .slack)),
        .init("C13", "Current, no data, 45 mm", .watch45, .complication(.current), Sample(data: .none)),
        .init("C14", "Current, tinted, 45 mm", .watch45, .complication(.current, .tinted)),
        .init("C15", "Current, always-on, 45 mm", .watch45, .complication(.current, .alwaysOn)),
        .init("C16", "Water and air, good, 45 mm", .watch45, .complication(.waterAir)),
        .init("C17", "Water and air, good, 40 mm", .watch40, .complication(.waterAir)),
        .init("C18", "Water and air, poor water, 45 mm", .watch45, .complication(.waterAir), Sample(water: .poor)),
        .init("C19", "Water and air, old sample, 45 mm", .watch45, .complication(.waterAir), Sample(water: .old)),
        .init("C20", "Water and air, no sample, 45 mm", .watch45, .complication(.waterAir), Sample(water: .none, beach: .none)),
        .init("C21", "Water and air, posted, 45 mm", .watch45, .complication(.waterAir), Sample(beach: .posted)),
        .init("C22", "Water and air, sewage discharge, 45 mm", .watch45, .complication(.waterAir), Sample(beach: .discharge)),
        .init("C23", "Water and air, sewage discharge, 40 mm", .watch40, .complication(.waterAir), Sample(beach: .discharge)),
        .init("C24", "Water and air, closed, 40 mm", .watch40, .complication(.waterAir), Sample(beach: .closed)),
        .init("C25", "Water and air, moderate air, 45 mm", .watch45, .complication(.waterAir), Sample(air: .moderate)),
        .init("C26", "Water and air, unhealthy air, 45 mm", .watch45, .complication(.waterAir), Sample(air: .unhealthy)),
        .init("C27", "Water and air, tinted, 45 mm", .watch45, .complication(.waterAir, .tinted)),
        .init("C28", "Water and air, tinted, sewage discharge, 45 mm", .watch45, .complication(.waterAir, .tinted), Sample(beach: .discharge)),
        .init("C29", "Water and air, always-on, sewage discharge, 45 mm", .watch45, .complication(.waterAir, .alwaysOn), Sample(beach: .discharge)),
        .init("C30", "Water and air, tinted, always-on, sewage discharge, 45 mm", .watch45, .complication(.waterAir, .tintedAlwaysOn), Sample(beach: .discharge)),
        .init("C31", "Wide, no data, 40 mm", .watch40, .complication(.wide), Sample(data: .none)),
        .init("C32", "Wide, low tide below 0 ft, 45 mm", .watch45, .complication(.wide), Sample(lowTides: [2.4, -1.4])),
        .init("C33", "Wide, low tide below 0 ft, 40 mm", .watch40, .complication(.wide), Sample(lowTides: [2.4, -1.4])),
        .init("C34", "Wide, tinted, low tide below 0 ft, 45 mm", .watch45, .complication(.wide, .tinted), Sample(lowTides: [2.4, -1.4])),
        .init("C35", "Wide, always-on, low tide below 0 ft, 45 mm", .watch45, .complication(.wide, .alwaysOn), Sample(lowTides: [2.4, -1.4])),
        .init("C36", "Water and air, same-day samples, Surfrider's higher, 45 mm", .watch45, .complication(.waterAir), Sample(water: .sameDay)),
    ]

    /// The App Store's screenshots, for `bin/ui-board --app-store`. They aren't on the board. The ID is
    /// the file's name in `ios/AppStore/screenshots`, and the numbers are their order in the store.
    static let store: [Picture] = [("iphone-medium", Device.mediumPhone), ("iphone-large", .largePhone)].flatMap { folder, device in [
        Picture("\(folder)/1-current", "Current", device, .screen(.current), Sample(wind: .gusty)),
        Picture("\(folder)/2-weather-and-water", "Weather and water", device, .screen(.water), Sample(wind: .gusty)),
        Picture("\(folder)/3-live", "Live", device, .screen(.live), Sample(wind: .gusty, waterTemp: 58.1), now: FixedClock.webcam),
        Picture("\(folder)/4-schedule", "Schedule", device, .screen(.schedule)),
        Picture("\(folder)/5-widgets", "Widgets", device, .widgets),
        Picture("\(folder)/6-bay", "Bay", device, .screen(.bay)),
    ] } + [("iphone-duo", Device.duo), ("ipad-13", .iPad13)].flatMap { folder, device in [
        Picture("\(folder)/1-current", "Current", device, .screen(.current), Sample(wind: .gusty)),
        Picture("\(folder)/2-weather-and-water", "Weather and water", device, .screen(.water), Sample(wind: .gusty)),
        Picture("\(folder)/3-live", "Live", device, .screen(.live), Sample(wind: .gusty, waterTemp: 58.1), now: FixedClock.webcam),
        Picture("\(folder)/4-schedule", "Schedule", device, .screen(.editSchedule)),
        Picture("\(folder)/5-bay", "Bay", device, .screen(.bay)),
    ] } + [
        Picture("watch/1-current", "Current page", .watch45, .watchPage(0)),
        Picture("watch/2-water", "Water page", .watch45, .watchPage(1)),
        Picture("watch/3-ahead", "Current page, scrubbed ahead", .watch45, .watchPage(0), scrub: 6),
    ]

    var surface: Surface {
        switch drawing {
        case .screen, .widgets: isWide ? .wide : .screens
        case .home: .home
        case .lock: .lock
        case .activity: .activities
        case .watchPage: .watchApp
        case .complication: .complications
        }
    }

    var isWide: Bool { [.iPadMini, .iPadMiniRotated, .iPad13, .duo].contains(device) }

    /// The system adds something here that the board can only imitate: tinting, dimming, the lock
    /// screen's or the Dynamic Island's material, or the space around it.
    var approximate: Bool {
        switch drawing {
        case .screen(let s): s == .liveSummary || s == .bay || s == .loadingDay
        case .home(_, let look), .complication(_, let look): look != .color
        case .lock, .activity, .widgets: true
        case .watchPage(_, let alwaysOn): alwaysOn
        }
    }

    /// What the board filters by.
    var states: [String] {
        var s = sample.data == .none ? [] : [sample.current.rawValue, sample.water.rawValue, sample.beach.rawValue, sample.air.rawValue]
        if sample.wind != .plain { s.append(sample.wind.rawValue) }
        if sample.data != .online { s.append(sample.data.rawValue) }
        s.append(scrub == 0 ? "Now" : scrub > 0 ? "Scrubbed ahead" : "Scrubbed back")
        switch drawing {
        case .home(_, let look), .complication(_, let look): s.append(look.rawValue)
        case .watchPage(_, true): s.append(Look.alwaysOn.rawValue)
        default: break
        }
        switch device {
        case .smallPhone: s.append("Small iPhone")
        case .mediumPhone: s.append("Medium iPhone")
        case .largePhone: s.append("Large iPhone")
        case .iPadMini: s.append("iPad mini")
        case .iPadMiniRotated: s.append("iPad mini, rotated")
        case .iPad13: s.append("13-inch iPad")
        case .duo: s.append("Open iPhone Duo")
        case .watch40: s.append("40 mm")
        case .watch45: s.append("45 mm")
        }
        return s
    }

    var json: [String: Any] {
        ["id": id, "name": name, "surface": surface.rawValue, "device": device.rawValue, "states": states, "approximate": approximate]
    }
}
