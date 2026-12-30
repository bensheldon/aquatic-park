import SwiftUI

extension GeometryProxy {
    /// The part of this view's height that an open iPhone Duo's fold crosses, with Apple's margins around
    /// it. Text and controls stay out of it. Nil where there's no fold.
    var fold: ClosedRange<CGFloat>? {
        #if UI_BOARD // No simulator can be opened by a command, so the board has its own fold.
        guard let screen = BoardFold.onScreen else { return nil }
        let top = frame(in: .global).minY
        return Fold.across(CGRect(x: 0, y: screen.lowerBound - top, width: size.width, height: screen.upperBound - screen.lowerBound), in: size)
        #else
        guard #available(iOS 27.1, *) else { return nil }
        // Inactive while the Duo is fully open, but the crease is still there.
        return reservedRegions(kind: .division, options: .includeInactive).lazy.compactMap { Fold.across($0.frame, in: size) }.first
        #endif
    }
}

enum Fold {
    /// A fold from side to side, in the middle of the view. One that runs up and down, or that only
    /// touches the view's top or bottom, doesn't divide it into an upper and a lower part.
    static func across(_ region: CGRect, in size: CGSize) -> ClosedRange<CGFloat>? {
        guard region.width > region.height, region.minY > size.height * 0.2, region.maxY < size.height * 0.8 else { return nil }
        return region.minY...region.maxY
    }
}
