import SwiftUI
import WidgetKit

/// The smallest text on the watch: Apple's minimum for watchOS.
let smallestText: CGFloat = 12

func boldFont(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }

extension View {
    /// `widgetAccentable`, but only without an argument, which the UI board can stand in for.
    @ViewBuilder func accentable(_ on: Bool) -> some View { if on { widgetAccentable() } else { self } }
}

/// "2.7": a current's speed, without its direction.
func knots(_ v: Double) -> String { String(format: "%.1f", abs(v)) }

/// "7:30", without "a" or "p".
func shortClock(_ t: Date) -> String { String(Parsers.clock(t).dropLast()) }
