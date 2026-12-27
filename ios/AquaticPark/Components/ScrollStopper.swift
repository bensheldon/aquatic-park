import SwiftUI

/// Stops a chart that's still coasting after a flick, so that going back to now lands on now and
/// stays there. SwiftUI can move a scroll view, but has no way to end its momentum.
/// Place `finder` inside the ScrollView's content.
@MainActor final class ScrollStopper {
    private weak var scrollView: UIScrollView?
    var finder: some View { ScrollViewFinder { [weak self] in self?.scrollView = $0 } }

    func stop() {
        guard let scrollView else { return }
        // Lets go of a finger that's still dragging.
        scrollView.panGestureRecognizer.isEnabled = false
        scrollView.panGestureRecognizer.isEnabled = true
        // Moving it to where it already is ends the momentum.
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
    }
}
