import CoreGraphics

/// How the Current and the weather and water tabs share a wide window's height, under the day picker.
struct WideCharts {
    /// Where the boxes above the time chart end.
    let top: CGFloat
    /// The tide panel's height, without its label.
    let tidePanel: CGFloat
    /// The weather chart's height below a fold.
    let lowerChart: CGFloat
    let isFolded: Bool

    /// The tide's label, and the space under it.
    private static let tideLabel: CGFloat = 28
    /// From the boxes above to the tide's label: a gap, and the padding in its box.
    private static let gap: CGFloat = 12

    init(height: CGFloat, fold: ClosedRange<CGFloat>?) {
        isFolded = fold != nil
        if let fold {
            top = fold.lowerBound
            tidePanel = max(0, height - fold.upperBound - (Self.gap - BoxStyle.gap) - Self.tideLabel)
            lowerChart = max(0, height - fold.upperBound - BoxStyle.gap)
        } else {
            tidePanel = min(max((height * 0.24).rounded(), 110), 260)
            top = height - Self.gap - Self.tideLabel - tidePanel
            lowerChart = 0
        }
    }
}
