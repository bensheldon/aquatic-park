import SwiftUI

/// How a tab arranges its parts. It comes from the room in the window, not from the device, so it also
/// fits an iPad's smaller windows and an iPhone Duo as it opens and closes.
enum ScreenLayout {
    /// One column, as on every iPhone.
    case phone
    /// Boxes across a wide window, one above another.
    case stacked
    /// Two boxes beside each other, in a window wider than it is tall.
    case sideBySide

    /// Wider than any iPhone, and wide enough for two boxes beside each other.
    static let wideWidth: CGFloat = 600

    /// iPadOS gives the tab bar at the top about two thirds of the window, and hides the tabs that don't
    /// fit behind an arrow. An upright iPad mini has no room for "0.2 kt flood" and "26 kt · 58°F".
    static func topTabBarFitsWind(width: CGFloat) -> Bool { width >= 800 }

    /// `window`: the whole window, without any tab bar at its side.
    init(window: CGSize) {
        self = window.width < Self.wideWidth ? .phone : window.width > window.height ? .sideBySide : .stacked
    }

    var isWide: Bool { self != .phone }
}

extension EnvironmentValues {
    @Entry var screenLayout = ScreenLayout.phone
    /// iPadOS puts the tab bar at the top of all but its narrow windows.
    @Entry var tabBarAtTop = false
}
