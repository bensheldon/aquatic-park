import SwiftUI

#if !UI_BOARD // The UI board draws these views in its own app.
@main
#endif
struct AquaticParkWatchApp: App {
    var body: some Scene {
        WindowGroup { WatchView() }
    }
}
