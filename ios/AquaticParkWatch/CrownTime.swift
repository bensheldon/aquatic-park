import SwiftUI

/// Lets the Digital Crown turn through time.
struct CrownTime: ViewModifier {
    @Binding var scrub: CrownScrub
    let now: Date
    let dataEnd: Date?
    @State private var crown = 0.0

    func body(content: Content) -> some View {
        let r = CrownScrub.range(now: now, dataEnd: dataEnd)
        content
            .focusable()
            .digitalCrownRotation($crown, from: r.lowerBound, through: r.upperBound, by: CrownScrub.step,
                                  sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) { _, h in if !scrub.turn(to: h, now: now), h != 0 { crown = 0 } }
            // Back to now, or turned on the other page.
            .onChange(of: scrub.hours, initial: true) { _, h in if abs(crown - h) > CrownScrub.step / 2 { crown = h } }
    }
}
