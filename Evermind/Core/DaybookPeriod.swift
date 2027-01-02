import Foundation

enum DaybookPeriod: String, CaseIterable {
    case daily = "Daily", weekly = "Weekly", monthly = "Monthly", yearly = "Yearly"

    var next: Self {
        switch self {
        case .daily: return .weekly
        case .weekly: return .monthly
        case .monthly: return .yearly
        case .yearly: return .daily
        }
    }

    private var component: Calendar.Component {
        switch self {
        case .daily: return .day
        case .weekly: return .weekOfYear
        case .monthly: return .month
        case .yearly: return .year
        }
    }

    // Stored purchase days are Gregorian civil dates. Use GMT for date math
    // and the user's first weekday for week boundaries, including at New Year.
    private static func calendar(_ firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    func move(_ selected: String, by step: Int, today: String) -> String? {
        let calendar = Self.calendar(Calendar.current.firstWeekday)
        guard let start = PurchaseDay.date(selected, zone: .gmt),
              let date = calendar.date(byAdding: component, value: step, to: start),
              calendar.component(.era, from: date) == 1 else { return nil }
        let result = min(PurchaseDay.key(date, zone: .gmt), today)
        return result == selected ? nil : result
    }

    /// The picker can move to today within the same period. Arrows and swipes
    /// must cross a period boundary, even when the target date is capped at today.
    func adjacent(to selected: String, forward: Bool, today: String,
                  firstWeekday: Int = Calendar.current.firstWeekday) -> String? {
        guard let target = move(selected, by: forward ? 1 : -1, today: today) else { return nil }
        if forward, target == today,
           let start = PurchaseDay.date(selected, zone: .gmt),
           let now = PurchaseDay.date(today, zone: .gmt),
           Self.calendar(firstWeekday).isDate(start, equalTo: now, toGranularity: component) { return nil }
        return target
    }

    struct Window {
        let period: DaybookPeriod
        let first: String
        let last: String
        let leading: Int
        let keys: [String]
        let summary: Daybook.Day
        let sections: [Daybook.Day]

        func expenseScope(today: String) -> Daybook.Scope {
            var filter = SpendingFilter(journalDay: first, today: today)
            if first != last {
                filter.period = .range
                filter.last = period == .weekly ? last : min(last, today)
            }
            return Daybook.Scope(filter: filter)
        }
    }

    func window(in index: Daybook, selected: String, firstWeekday: Int = Calendar.current.firstWeekday) -> Window {
        let calendar = Self.calendar(firstWeekday)
        guard self != .daily, let anchor = PurchaseDay.date(selected, zone: .gmt),
              let range = calendar.dateInterval(of: component, for: anchor) else {
            return Window(period: self, first: selected, last: selected, leading: 0, keys: [selected],
                          summary: index.day(selected), sections: [])
        }
        let first = PurchaseDay.key(range.start, zone: .gmt)
        let count = calendar.dateComponents([.day], from: range.start, to: range.end).day ?? 1
        let last = PurchaseDay.offset(first, by: count - 1) ?? selected
        let leading = (calendar.component(.weekday, from: range.start) - firstWeekday + 7) % 7
        let keys = self == .yearly
            ? (1...12).map { String(first.prefix(4)) + String(format: "-%02d-01", $0) }
            : (0..<count).compactMap { PurchaseDay.offset(first, by: $0) }
        let days = index.days.filter { first <= $0.id && $0.id <= last }
        let entries = days.flatMap(\.entries)
        let sections: [Daybook.Day]
        if self == .yearly {
            let grouped = Dictionary(grouping: entries) { String($0.day.prefix(7)) + "-01" }
            sections = grouped.keys.sorted(by: >).map { Daybook.Day(id: $0, entries: grouped[$0, default: []]) }
        } else {
            sections = days
        }
        return Window(period: self, first: first, last: last, leading: leading, keys: keys,
                      summary: Daybook.Day(id: selected, entries: entries), sections: sections)
    }
}
