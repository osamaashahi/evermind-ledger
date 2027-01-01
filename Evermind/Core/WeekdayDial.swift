/// Cumulative finger travel, in points. Keep the last emitted civil day here
/// because several pan updates can arrive before SwiftUI redraws the journal.
struct WeekdayDial: Equatable {
    static let step = 28.0
    private var anchor = 0.0
    private var current: String?
    private var trailing: String?

    func days(selected: String, today: String) -> [String] {
        // Keep the highlighted day at the near edge when crossing the seventh
        // day, instead of jumping from the first cell back to the last one.
        let end = selected == current ? min(trailing ?? today, today) : today
        return Daybook.strip(selected: selected, today: end)
    }

    mutating func begin(selected: String, today: String) {
        trailing = days(selected: selected, today: today).last
        current = selected
        anchor = 0
    }

    /// Positive travel follows the weekday labels toward today. Discard
    /// overscroll at the limit so reversing direction responds immediately.
    mutating func scrub(translation: Double, today: String) -> String? {
        guard let current, let trailing, translation.isFinite else { return nil }
        let travel = translation - anchor
        if current == today && travel > 0 {
            anchor = translation
            return nil
        }
        guard let steps = Int(exactly: (travel / Self.step).rounded(.towardZero)),
              steps != 0 else { return nil }
        let target = PurchaseDay.offset(current, by: steps) ?? (steps < 0 ? "0001-01-01" : today)
        let next = min(today, target)
        if next == today || next == "0001-01-01" {
            anchor = translation
        } else {
            anchor += Double(steps) * Self.step
        }
        guard next != current else { return nil }
        self.current = next
        // Move the seven-day window just enough to keep the selection visible.
        self.trailing = min(max(trailing, next), PurchaseDay.offset(next, by: 6) ?? today)
        return next
    }
}
