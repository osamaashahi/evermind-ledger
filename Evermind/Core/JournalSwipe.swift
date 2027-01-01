import Foundation

/// Measure the actual drag, never projected velocity. A quick short swipe
/// should reveal Delete without committing an irreversible deletion.
struct JournalSwipe {
    enum Target { case closed, revealed, delete }

    static let actionWidth: CGFloat = 76
    let width: CGFloat
    let isOpen: Bool
    let rightToLeft: Bool

    static func horizontal(x: CGFloat, y: CGFloat) -> Bool {
        abs(x) > 1.5 * abs(y)
    }

    func distance(_ translation: CGFloat) -> CGFloat {
        let start = isOpen ? Self.actionWidth : 0
        let change = rightToLeft ? translation : -translation
        return max(0, min(start + change, width))
    }

    func target(_ translation: CGFloat) -> Target {
        let travel = distance(translation)
        // Always leave room for a deliberate second pull from the open position.
        if travel >= max(width * 0.68, Self.actionWidth + 44) { return .delete }
        return travel >= Self.actionWidth / 2 ? .revealed : .closed
    }
}
