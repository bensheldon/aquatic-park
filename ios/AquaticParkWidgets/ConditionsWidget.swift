import SwiftUI
import WidgetKit

struct ConditionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Conditions", provider: ConditionsProvider()) { entry in
            ConditionsWidgetView(entry: entry)
                .containerBackground(Color.black, for: .widget)
                .widgetURL(URL(string: "aquaticpark://current"))
        }
        .configurationDisplayName("Aquatic Park")
        .description("The current at Aquatic Park, with the water and the weather.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
