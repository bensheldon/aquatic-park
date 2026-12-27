import SwiftUI

/// The Current tab's chart in two layers, so a scroll frame doesn't redraw the curve:
/// - `CurrentTrack`: the whole curve, drawn once into the scroll view's content. The scroll view
///   moves it natively, so it can't lag the finger.
/// - `CurrentOverlay`: what depends on the selected time (the marker, the dot, the peaks' labels, the
///   speed scale along the top), drawn over it. It's small and cheap.
/// Both lay out across the width with `CurrentLayout`.
enum CurrentLayout {
    static let gutter: CGFloat = 34, room: CGFloat = 36
    /// Space above the track for the speed scale.
    static let header: CGFloat = 40
    static func x(_ v: Double, width: CGFloat, maxKt: Int) -> CGFloat {
        let left = gutter + room, right = width - room
        let mid = (left + right) / 2, half = (right - left) / 2
        return mid + half * CGFloat(max(-Double(maxKt), min(Double(maxKt), v)) / Double(maxKt))
    }
    static func mid(width: CGFloat) -> CGFloat { (gutter + room + width - room) / 2 }

    /// The tide panel's height under the current: 160 points, or less on a small iPhone, so the current
    /// chart isn't too short. `available` is the room for both.
    static func panelHeight(available: CGFloat) -> CGFloat { min(160, (available * 0.3).rounded()) }

    /// Where a time label on the left starts: at the box's padding, or nearer the edge where a wide one
    /// would run into the chart or a peak's labels. `peaks`: each ebb peak's `x` and `y` in the chart.
    static func timeLabelX(width: CGFloat, y: CGFloat, ebbPeaks peaks: [CGPoint]) -> CGFloat {
        // A peak's labels can be held inside the chart, 14 points from the peak.
        let near = peaks.filter { abs($0.y - y) < 2 * labelsReach + 7 }.map { $0.x - labelsWidth }
        let end = min(gutter, near.min() ?? gutter) - 3
        return max(0, min(BoxStyle.padding, end - width))
    }

    /// From a peak to the far side of its labels.
    static let labelsWidth: CGFloat = 52

    /// Half the height of a peak's two labels, its speed over its time.
    private static let labelsReach: CGFloat = 14

    /// Where the labels of a peak at `y` go. Near the top or bottom they're held inside
    /// for up to `shift` points, then fade out, like the tide's. Nil when they don't show.
    static func peakLabels(y: CGFloat, viewport: CGFloat) -> (y: CGFloat, opacity: Double)? {
        let shift: CGFloat = 14, fade: CGFloat = 5
        let held = min(max(y, labelsReach), viewport - labelsReach), over = abs(y - held)
        guard over < shift + fade else { return nil }
        return (held, over <= shift ? 1 : Double(1 - (over - shift) / fade))
    }

    /// Whether a line across the chart would cross the speed or the time of the peak labels at `y`. It passes
    /// between them when they're level with it.
    static func lineCrosses(labelsAt y: CGFloat, lineY: CGFloat) -> Bool {
        let d = abs(y - lineY)
        return d > 1 && d < labelsReach + 1
    }
}
