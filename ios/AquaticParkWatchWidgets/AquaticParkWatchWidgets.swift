import SwiftUI
import WidgetKit

#if !UI_BOARD // The UI board draws these views in its own app.
@main
#endif
struct AquaticParkWatchWidgets: WidgetBundle {
    var body: some Widget {
        TideCurrentComplication()
        SmallComplication()
        WaterAirComplication()
    }
}
