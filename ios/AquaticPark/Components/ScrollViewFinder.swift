import SwiftUI

/// Finds the UIScrollView around it.
struct ScrollViewFinder: UIViewRepresentable {
    let found: (UIScrollView) -> Void
    func makeUIView(context: Context) -> Finder { Finder(found) }
    func updateUIView(_ uiView: Finder, context: Context) {}

    final class Finder: UIView {
        private let found: (UIScrollView) -> Void
        init(_ found: @escaping (UIScrollView) -> Void) { self.found = found; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var v = superview
            while let view = v {
                if let scroll = view as? UIScrollView { found(scroll); return }
                v = view.superview
            }
        }
    }
}
