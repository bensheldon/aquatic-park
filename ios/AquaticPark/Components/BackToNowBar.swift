import SwiftUI

/// Time travel takes over the screen: the tab bar (whose readouts are for now) hides, and a
/// "Back to now" button fades in exactly where it was. The bottom space is always reserved, so
/// showing or hiding the tab bar never resizes the view.
struct BackToNowBar: ViewModifier {
    let traveling: Bool
    /// The time on screen, which decides where the icon points.
    let time: Date
    let action: () -> Void
    /// Tab bar + home indicator, measured while the tab bar shows. Shared across tabs, so a tab
    /// first opened mid–time travel (tab bar already hidden) still reserves the right space.
    /// Every screen uses the one shared measurement, so their charts sit at the same height.
    /// (Each screen kept its own copy, and the inset reads a point or so differently depending on
    /// when a screen first appears, which moved one tab's chart down by a point.)
    @AppStorage("tabBarInset") private var storedInset: Double = 90
    /// The status bar and the tab bar below it, where iPadOS puts the tab bar at the top. Kept for the
    /// same reason as `storedInset`.
    @AppStorage("tabBarTopInset") private var storedTop: Double = 86
    @Environment(\.tabBarAtTop) private var atTop
    /// This screen's insets now, which say whether the tab bar is at the side (see `TabBarRoom`).
    @State private var insets = EdgeInsets()
    private var atSide: Bool { atSide(insets) }
    private var reservedBottom: CGFloat { TabBarRoom.bottom(inset: insets.bottom, elsewhere: atSide || atTop, saved: storedInset) }
    @MainActor static var measured: CGFloat {
        get { let v = UserDefaults.standard.double(forKey: "tabBarInset"); return v > 0 ? v : 90 }
        set { UserDefaults.standard.set(Double(newValue), forKey: "tabBarInset") }
    }

    func body(content: Content) -> some View {
        content
            .padding(.bottom, reservedBottom)
            .padding(.top, atTop ? storedTop : 0)
            .ignoresSafeArea(.container, edges: atTop ? [.top, .bottom] : .bottom)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { measure(g.safeAreaInsets) }
                    .onChange(of: g.safeAreaInsets) { _, v in measure(v) }
            })
            .overlay(alignment: atTop ? .top : atSide ? (insets.trailing > insets.leading ? .bottomTrailing : .bottomLeading) : .bottom) {
                // Only in the view while traveling, so VoiceOver and UI tests see it only then.
                if traveling {
                    if atTop { topButton } else if atSide { sideButton } else { bottomButton }
                }
            }
            .toolbar(traveling ? .hidden : .visible, for: .tabBar)
            .animation(.easeInOut(duration: 0.25), value: traveling)
    }
}

extension BackToNowBar {
    private var symbol: String { BackToNow.symbol(showing: time, now: AppClock.now()) }

    private var button: some View {
        Button(action: action) {
            Label("Back to now", systemImage: symbol)
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .accessibilityIdentifier("backToNow")
        .foregroundStyle(Palette.primary)
    }

    /// Where the tab bar was, under the status bar.
    private var topButton: some View {
        button
            .padding(.top, max(0, storedTop - 50))
            .ignoresSafeArea(.container, edges: .top)
            .transition(.opacity)
    }

    private var bottomButton: some View {
        button
        .frame(maxWidth: .infinity)
        // Centered where the floating tab bar sits, above the home indicator.
        .padding(.bottom, max(0, reservedBottom - 50))
        .ignoresSafeArea(.container, edges: .bottom)
        .transition(.opacity)
    }

    /// In the side column, where the tab bar was, so it doesn't cover the charts.
    private var sideButton: some View {
        let width: CGFloat = 68
        return Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).accessibilityHidden(true)
                Text("Back to now").font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
            }
            .padding(.vertical, 12)
            .frame(width: width)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .accessibilityIdentifier("backToNow")
        .foregroundStyle(Palette.primary)
        .padding(.bottom, 25)
        // Out of the content and into the column beside it.
        .offset(x: insets.trailing > insets.leading ? width : -width)
        .transition(.opacity)
    }

    private func measure(_ new: EdgeInsets) {
        insets = new
        if atTop, let v = TabBarRoom.topToSave(inset: new.top, traveling: traveling) { storedTop = v }
        if let v = TabBarRoom.toSave(inset: new.bottom, elsewhere: atTop || atSide(new), traveling: traveling, saved: storedInset) { storedInset = v }
    }

    private func atSide(_ i: EdgeInsets) -> Bool { TabBarRoom.isAtSide(leading: i.leading, trailing: i.trailing) }
}

extension View {
    func backToNowBar(traveling: Bool, time: Date, action: @escaping () -> Void) -> some View {
        modifier(BackToNowBar(traveling: traveling, time: time, action: action))
    }

    /// The tab bar is where the title would be at the top of an iPad, and it already names the tab.
    func titleHiddenUnderTabBar() -> some View { modifier(TitleHiddenUnderTabBar()) }
}

private struct TitleHiddenUnderTabBar: ViewModifier {
    @Environment(\.tabBarAtTop) private var atTop
    func body(content: Content) -> some View { content.toolbar(atTop ? .hidden : .automatic, for: .navigationBar) }
}
