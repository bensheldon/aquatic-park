import CoreGraphics

/// The room each screen keeps for the tab bar, so that nothing moves when time travel hides it.
enum TabBarRoom {
    /// A tab bar makes the inset on its edge bigger than this. The home indicator alone makes it 34.
    static let smallestTabBar: CGFloat = 40

    /// A tab bar never makes the inset bigger than this: with the home indicator it's about 80. The
    /// keyboard does, and on an iPad it can show beside the charts, for the schedule editor.
    static let largestTabBar: CGFloat = 130

    /// The guess before the first measurement.
    static let guess: Double = 90

    /// On a closed iPhone Duo, iOS puts the tab bar in a column at the side. The column stays, as an
    /// inset, while the tab bar is hidden. Other iPhones have no side insets in portrait.
    static func isAtSide(leading: CGFloat, trailing: CGFloat) -> Bool { max(leading, trailing) > smallestTabBar }

    /// The room to keep at the bottom: only the home indicator's where the tab bar is at the side, or
    /// else the tab bar's saved height, because the inset shrinks while the tab bar is hidden.
    static func bottom(inset: CGFloat, atSide: Bool, saved: Double) -> CGFloat { atSide ? inset : CGFloat(usable(saved)) }

    /// The tab bar's height to save, or nil to keep the saved one. While the tab bar is hidden or on
    /// its way back, the inset is only the home indicator's, so a small one never counts.
    static func toSave(inset: CGFloat, atSide: Bool, traveling: Bool, saved: Double) -> Double? {
        guard !atSide, !traveling, inset > smallestTabBar, inset <= largestTabBar else { return nil }
        // Whole points, and only the largest seen: the inset is a little smaller during the tab
        // bar's animations.
        let v = Double(inset.rounded()), saved = usable(saved)
        return v > saved || saved == guess ? v : nil
    }

    /// Earlier versions could save the keyboard's height.
    private static func usable(_ saved: Double) -> Double { saved > Double(largestTabBar) ? guess : saved }
}
