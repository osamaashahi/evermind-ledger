import Foundation

/// The chart and the journal share Gregorian civil dates and the same priced entries.
struct DaybookRidge {
    struct Point: Identifiable {
        let key: String
        let end: String
        let day: String
        let selection: String
        let group: Daybook.Day
        let future: Bool

        var id: String { key }
    }

    let points: [Point]
    let active: Int
    let fractions: [Double?]
    let comparable: Bool

    init(period: DaybookPeriod, index: Daybook, window: DaybookPeriod.Window,
         selected: String, today: String, firstWeekday: Int = Calendar.current.firstWeekday) {
        func point(_ key: String, through end: String, selection: String, group: Daybook.Day) -> Point {
            Point(key: key, end: end, day: min(end, today), selection: selection,
                  group: group, future: key > today)
        }

        let samples: [Point]
        switch period {
        case .daily:
            let last = min(PurchaseDay.offset(selected, by: 3) ?? today, today)
            let first = PurchaseDay.offset(last, by: -6) ?? "0001-01-01"
            samples = (0..<7).compactMap { offset in
                guard let key = PurchaseDay.offset(first, by: offset), key <= today else { return nil }
                return point(key, through: key, selection: key, group: index.day(key))
            }
        case .weekly:
            // Show one later week when possible. Taps preserve the weekday,
            // while the moon represents the last elapsed day of each week.
            let last = window.last < today ? 1 : 0
            samples = ((last - 3)...last).compactMap { offset in
                guard let day = PurchaseDay.offset(selected, by: offset * 7) else { return nil }
                let selection = min(day, today)
                let week = offset == 0 ? window : DaybookPeriod.weekly.window(
                    in: index, selected: selection, firstWeekday: firstWeekday)
                return point(week.first, through: week.last, selection: selection, group: week.summary)
            }
        case .monthly, .yearly:
            let groups = Dictionary(uniqueKeysWithValues: window.sections.map { ($0.id, $0) })
            samples = window.keys.enumerated().map { i, key in
                let group = groups[key] ?? Daybook.Day(id: key, entries: [])
                if period == .monthly {
                    return point(key, through: key, selection: key, group: group)
                }
                let end = i + 1 < window.keys.count
                    ? PurchaseDay.offset(window.keys[i + 1], by: -1) ?? key
                    : window.last
                let selection = [selected, today].first { key <= $0 && $0 <= end } ?? key
                return point(key, through: end, selection: selection, group: group)
            }
        }

        points = samples
        active = samples.firstIndex { $0.key <= selected && selected <= $0.end } ?? 0
        let amounts = Self.amounts(in: samples)
        comparable = amounts != nil
        let peak = Double(max(1, amounts?.max() ?? 0))
        fractions = samples.indices.map { i in
            samples[i].future ? nil : Double(amounts?[i] ?? 0) / peak
        }
    }

    /// Preserve every point for inspection even when comparing heights would be misleading.
    /// Only committed amounts contribute. A pending-only day sits on the baseline.
    private static func amounts(in points: [Point]) -> [Int64]? {
        var currency: LedgerCurrency?
        var total: Int64 = 0
        var amounts: [Int64] = []
        for point in points {
            guard !point.future else {
                amounts.append(0)
                continue
            }
            guard let totals = point.group.totals, totals.count <= 1 else { return nil }
            if let code = totals.keys.first {
                guard currency == nil || currency == code else { return nil }
                currency = code
            }
            let amount = totals.values.first ?? 0
            let sum = total.addingReportingOverflow(amount)
            guard amount >= 0, !sum.overflow else { return nil }
            total = sum.partialValue
            amounts.append(amount)
        }
        return amounts
    }
}
