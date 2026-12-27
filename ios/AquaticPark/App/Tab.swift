import Foundation

/// The tabs at the bottom of the screen.
/// Water and Weather are two tabs onto the same water and weather screen, each with its own preview.
enum Tab: Hashable { case live, current, weather, water, bay, schedule }
