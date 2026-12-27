import SwiftUI
import WidgetKit

struct WaterAirComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WaterAir", provider: MomentProvider()) { entry in
            WaterAirView(glance: entry.moment.glance).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Water and air quality")
        .description("The city's latest water sample or beach warning, and the AQI.")
        .supportedFamilies([.accessoryCircular])
    }
}
