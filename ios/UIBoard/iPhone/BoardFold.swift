import CoreGraphics

/// Stands in for an open iPhone Duo's fold: a simulator can't be opened by a command, so the board uses a
/// window of the open Duo's size, which has no fold.
enum BoardFold {
    /// Halfway down the 951 points, with room on each side.
    static let duo: ClosedRange<CGFloat> = 467...484
    /// Where the fold crosses the screen in this picture.
    nonisolated(unsafe) static var onScreen: ClosedRange<CGFloat>?
}
