import Foundation

/// Over the disc a short swipe starts at the current period. On the arc
/// the finger points directly at a label, even after reversing direction.
struct SundialScrub {
    private let start: Int
    private var trackingArc = false
    private(set) var moved = false

    init(_ period: DaybookPeriod) {
        start = DaybookPeriod.allCases.firstIndex(of: period) ?? 0
    }

    mutating func update(translation: CGFloat, location: CGPoint, panel: CGRect) -> DaybookPeriod {
        let periods = DaybookPeriod.allCases
        if !panel.isEmpty && location.x < panel.minX + panel.width * 0.55 {
            trackingArc = true
        }
        if trackingArc && !panel.isEmpty {
            moved = true
            let fraction = (location.y - panel.minY) / panel.height
            return periods[fraction < 0.247 ? 0 : fraction < 0.5 ? 1 : fraction < 0.753 ? 2 : 3]
        }
        moved = moved || abs(translation) >= 9
        let step = Int((translation / 29).rounded())
        return periods[min(periods.count - 1, max(0, start + step))]
    }
}
