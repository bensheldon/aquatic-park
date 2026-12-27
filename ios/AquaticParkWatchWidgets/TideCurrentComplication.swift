import SwiftUI
import WidgetKit

struct TideCurrentComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TideCurrent", provider: MomentProvider()) { entry in
            WideView(moment: entry.moment).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Tide and current")
        .description("The tide and the current, now and next.")
        .supportedFamilies([.accessoryRectangular])
    }
}
