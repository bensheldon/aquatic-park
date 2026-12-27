import SwiftUI
import WidgetKit

struct SmallComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TideCurrentSmall", provider: MomentProvider()) { entry in
            RoundView(moment: entry.moment).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Current")
        .description("The current now, and the next slack or max.")
        .supportedFamilies([.accessoryCircular])
    }
}
