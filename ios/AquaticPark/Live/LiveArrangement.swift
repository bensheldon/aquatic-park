import SwiftUI

/// The Live tab in a wide window: the webcam, the summary beside or below it, and the "Updated" line
/// under them. It fills the room above the time dial.
struct LiveArrangement: Layout {
    let sideBySide: Bool
    /// The room above the dial.
    let height: CGFloat
    /// Where a fold crosses that room.
    var fold: ClosedRange<CGFloat>?

    static let footer: CGFloat = 30
    /// The summary's narrowest box, and its lowest one beside the webcam.
    static let summaryWidth: CGFloat = 300, summaryHeight: CGFloat = 400

    struct Frames: Equatable { var webcam: CGRect, summary: CGRect, footer: CGRect }

    func frames(width: CGFloat) -> Frames {
        let gap = BoxStyle.gap, bottom = max(height - Self.footer, 0)
        let footer = CGRect(x: 0, y: bottom, width: width, height: Self.footer)
        if sideBySide {
            let w = min(width - gap - max(Self.summaryWidth, (width * 0.29).rounded()), (bottom * 16 / 9).rounded()), h = (w * 9 / 16).rounded()
            let row = min(bottom, max(h, Self.summaryHeight))
            return Frames(webcam: CGRect(x: 0, y: 0, width: w, height: h),
                          summary: CGRect(x: w + gap, y: 0, width: width - w - gap, height: row),
                          footer: CGRect(x: 0, y: row, width: width, height: Self.footer))
        }
        // The webcam never takes more than its half of a folding screen, or the summary's room.
        let h = min((width * 9 / 16).rounded(), fold?.lowerBound ?? height * 0.6), w = (h * 16 / 9).rounded()
        let top = max(h + gap, fold?.upperBound ?? 0)
        return Frames(webcam: CGRect(x: ((width - w) / 2).rounded(), y: 0, width: w, height: h),
                      summary: CGRect(x: 0, y: top, width: width, height: max(bottom - top, 0)), footer: footer)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let f = frames(width: bounds.width)
        for (view, frame) in zip(subviews, [f.webcam, f.summary, f.footer]) {
            view.place(at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY), anchor: .center, proposal: ProposedViewSize(frame.size))
        }
    }
}
