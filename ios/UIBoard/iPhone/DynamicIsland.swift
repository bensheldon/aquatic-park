import SwiftUI
import WidgetKit
import ActivityKit

// Stand-ins for Apple's types of the same names. Apple's keep their views to themselves; these hand
// them over, so the board can draw what `ScheduleLiveActivity` puts in the Dynamic Island.

struct ActivityViewContext<A: ActivityAttributes> {
    var attributes: A
    var state: A.ContentState
    var isStale = false
}

struct ActivityConfiguration<A: ActivityAttributes>: WidgetConfiguration {
    let lockScreen: (ActivityViewContext<A>) -> AnyView
    let island: (ActivityViewContext<A>) -> DynamicIsland
    init(for type: A.Type, @ViewBuilder content: @escaping (ActivityViewContext<A>) -> some View,
         dynamicIsland: @escaping (ActivityViewContext<A>) -> DynamicIsland) {
        lockScreen = { AnyView(content($0)) }; island = dynamicIsland
    }
    var body: some WidgetConfiguration { EmptyWidgetConfiguration() }
}

struct DynamicIslandExpandedRegion {
    enum Position { case leading, trailing, center, bottom }
    let position: Position
    let view: AnyView
    init(_ position: Position, @ViewBuilder content: () -> some View) { self.position = position; view = AnyView(content()) }
}

@resultBuilder enum DynamicIslandRegions {
    static func buildBlock(_ regions: DynamicIslandExpandedRegion...) -> [DynamicIslandExpandedRegion] { regions }
}

struct DynamicIsland {
    let regions: [DynamicIslandExpandedRegion]
    let leading: AnyView, trailing: AnyView, small: AnyView
    init(@DynamicIslandRegions expanded: () -> [DynamicIslandExpandedRegion], @ViewBuilder compactLeading: () -> some View,
         @ViewBuilder compactTrailing: () -> some View, @ViewBuilder minimal: () -> some View) {
        regions = expanded(); leading = AnyView(compactLeading()); trailing = AnyView(compactTrailing()); small = AnyView(minimal())
    }
    func widgetURL(_ url: URL?) -> DynamicIsland { self }
    func keylineTint(_ color: Color?) -> DynamicIsland { self }

    private func region(_ p: DynamicIslandExpandedRegion.Position) -> AnyView? { regions.first { $0.position == p }?.view }

    var compact: some View {
        HStack(spacing: 0) { leading.frame(width: 52, alignment: .leading); Color.clear.frame(width: 124); trailing.fixedSize().frame(width: 52, alignment: .trailing) }
            .padding(.horizontal, 8).frame(height: 37).background(.black, in: Capsule())
    }

    var minimal: some View { small.frame(width: 37, height: 37).background(.black, in: Circle()) }

    /// The camera is at the top in the middle, with the center region under it.
    var expanded: some View {
        VStack(spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                region(.leading)
                VStack(spacing: 0) { Color.clear.frame(width: 124, height: 26); region(.center) }.frame(maxWidth: .infinity)
                region(.trailing)
            }
            region(.bottom)
        }
        .padding(EdgeInsets(top: 12, leading: 18, bottom: 18, trailing: 18))
        .frame(width: 408).background(.black, in: RoundedRectangle(cornerRadius: 42, style: .continuous))
    }
}
