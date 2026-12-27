import SwiftUI

#if !UI_BOARD // The UI board draws these views in its own app.
@main
#endif
struct AquaticParkApp: App {
    @State private var store = DashboardStore()
    var body: some Scene {
        WindowGroup {
            DashboardView(store: store).preferredColorScheme(.dark)
        }
        // Keeps weekly swims' Live Activities scheduled when the app isn't opened.
        .backgroundTask(.appRefresh(ScheduleActivities.refreshTask)) { await ScheduleActivities.backgroundRefresh() }
    }
}
