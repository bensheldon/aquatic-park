import SwiftUI

/// Turns off UIKit's scroll-to-top for the enclosing UIScrollView. Re-tapping the selected tab
/// (or tapping the status bar) would otherwise jump our invisible time-scrolling views to the
/// start of the data. Place it inside the ScrollView's content.
struct DisableScrollToTop: View {
    var body: some View { ScrollViewFinder { $0.scrollsToTop = false } }
}
