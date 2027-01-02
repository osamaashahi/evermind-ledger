import Foundation

/// A vertical swipe on the dial is relative to the original period. Once the
/// finger reaches the labels, track their positions for the rest of the drag.
struct SundialScrub {
    private let start: Int
    private var current: Int
    private var trackingArc = false
    private(set) var moved = false

    init(_ period: DaybookPeriod) {
        start = DaybookPeriod.allCases.firstIndex(of: period) ?? 0
        current = start
    }

    mutating func update(translation: CGFloat, location: CGPoint, panel: CGRect) -> DaybookPeriod {
        let periods = DaybookPeriod.allCases
        let enteredArc = !trackingArc && !panel.isEmpty && location.x < panel.minX + panel.width * 0.55
        trackingArc = trackingArc || enteredArc
        moved = moved || trackingArc || abs(translation) >= 9

        // Keep the selection steady when a finger trembles at a midpoint.
        // The first contact with the labels always picks the nearest one.
        let margin: CGFloat = enteredArc ? 0 : 3
        let onArc = trackingArc && !panel.isEmpty
        let position = onArc ? location.y - panel.minY : translation
        func boundary(after index: Int) -> CGFloat {
            if onArc {
                // Midpoints of the four labels on the curved scale.
                return panel.height * [0.247, 0.5, 0.753][index]
            }
            return (CGFloat(index - start) + 0.5) * 29
        }
        while current < periods.count - 1 && position > boundary(after: current) + margin {
            current += 1
        }
        while current > 0 && position < boundary(after: current - 1) - margin {
            current -= 1
        }
        return periods[current]
    }
}
