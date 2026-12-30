import SwiftUI

#if !UI_BOARD // The UI board draws these views in its own app.
@main
#endif
struct AquaticParkApp: App {
    @State private var store = DashboardStore()
    @State private var schedules = ScheduleStore(cloud: NSUbiquitousKeyValueStore.default)
    var body: some Scene {
        WindowGroup {
            DashboardView(store: store, schedules: schedules).preferredColorScheme(.dark)
        }
        // Keeps weekly swims' Live Activities scheduled when the app isn't opened.
        .backgroundTask(.appRefresh(ScheduleActivities.refreshTask)) {
            // First, so swims changed on another device get their Live Activities changed too.
            await schedules.refresh()
            await ScheduleActivities.backgroundRefresh()
        }
    }
}
