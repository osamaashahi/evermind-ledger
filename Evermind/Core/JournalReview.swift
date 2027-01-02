import Foundation

/// A category's share always has a single currency and the same denominator as the header.
struct JournalCategory: Identifiable {
    struct ID: Hashable {
        let category: ExpenseCategory
        let currency: LedgerCurrency
    }
    let id: ID
    let purchases: [Purchase]
    let amount: Int64
    let total: Int64

    var share: String {
        guard total > 0 else { return "—" }
        if amount == total { return "100%" }
        let value = Int((100 * Double(amount) / Double(total)).rounded())
        if value == 0 && amount > 0 { return "<1%" }
        return value == 100 ? ">99%" : "\(value)%"
    }

    struct Slice: Identifiable {
        let group: JournalCategory
        let start: Double
        let end: Double
        var id: JournalCategory.ID { group.id }
    }

    /// Build a separate clockwise scale for each currency. Derive endpoints
    /// from cumulative minor units so rounded labels never size the segments.
    static func rings(for groups: [Self]) -> [LedgerCurrency: [Slice]] {
        Dictionary(grouping: groups, by: \.id.currency).mapValues { rows in
            var running: Int64 = 0
            return rows.compactMap { row in
                guard row.total > 0, row.amount > 0 else { return nil }
                let start = Double(running) / Double(row.total)
                running += row.amount
                return Slice(group: row, start: start, end: Double(running) / Double(row.total))
            }
        }
    }

    static func groups(in day: Daybook.Day) -> [Self]? {
        guard let totals = day.totals else { return nil }
        let groups = Dictionary(grouping: day.entries.compactMap(\.purchase)) {
            ID(category: $0.category, currency: $0.currency)
        }
        return groups.map { key, purchases in
            // The checked per-currency sum above bounds every positive subset.
            Self(id: key, purchases: purchases, amount: purchases.reduce(0) { $0 + $1.amountMinor },
                 total: totals[key.currency, default: 0])
        }.sorted {
            if $0.id.currency.code != $1.id.currency.code { return $0.id.currency.code < $1.id.currency.code }
            if $0.amount != $1.amount { return $0.amount > $1.amount }
            return $0.id.category.title < $1.id.category.title
        }
    }
}

extension SpendingTrends {
    /// Highlight a substantial unmatched payment while keeping it in the totals.
    var reviewPurchase: Purchase? {
        guard scope == .all, current.pending == 0, previous.pending == 0,
              let delta, delta > 0, current.purchases.count > 1 else { return nil }
        let prior = Set(previous.purchases.map { TrendScope.item($0.category, $0.item, $0.variety).id })
        return current.purchases.filter {
            $0.amountMinor >= delta / 3 + (delta % 3 == 0 ? 0 : 1)
                && !prior.contains(TrendScope.item($0.category, $0.item, $0.variety).id)
        }.max { $0.amountMinor < $1.amountMinor }
    }

    struct PacePoint: Identifiable {
        let id: Int
        let day: String
        let current: Int64
        let previous: Int64
    }

    var pace: [PacePoint] {
        guard selected.isPartial, !scope.isBill, delta != nil else { return [] }
        // A week has seven daily observations. A year has twelve monthly ones.
        func keys(_ period: TrendPeriod) -> [String] {
            if period.interval == .yearly {
                let count = Int(period.end.dropFirst(5).prefix(2)) ?? 0
                return (0..<count).map { String(period.start.prefix(5)) + String(format: "%02d", $0 + 1) }
            }
            let limit = period.interval == .weekly ? 7 : 31
            return (0..<limit).compactMap { step in
                guard let day = PurchaseDay.offset(period.start, by: step), day <= period.end else { return nil }
                return day
            }
        }
        let dates = keys(current), prior = keys(previous)
        guard dates.count > 1, dates.count == prior.count else { return [] }
        func running(_ period: TrendPeriod, _ keys: [String]) -> [Int64] {
            let length = period.interval == .yearly ? 7 : 10
            var paid: [String: Int64] = [:]
            for purchase in period.purchases {
                paid[String(purchase.paidDay.prefix(length)), default: 0] += purchase.amountMinor
            }
            var total: Int64 = 0
            return keys.map { total += paid[$0, default: 0]; return total }
        }
        let a = running(current, dates), b = running(previous, prior)
        return dates.indices.map { i in
            let date: String
            if current.interval == .yearly {
                // The point includes the full month, up to the comparison cutoff.
                date = i == dates.count - 1 ? current.end :
                    PurchaseDay.offset(dates[i + 1] + "-01", by: -1) ?? current.end
            } else {
                date = dates[i]
            }
            return PacePoint(id: i + 1, day: date, current: a[i], previous: b[i])
        }
    }

    static func monthIndex(for day: String, today: String) -> Int? {
        guard let from = PurchaseDay.date(String(day.prefix(7)) + "-01", zone: .gmt),
              let to = PurchaseDay.date(String(today.prefix(7)) + "-01", zone: .gmt) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let distance = calendar.dateComponents([.month], from: from, to: to).month,
              (0..<6).contains(distance) else { return nil }
        return 5 - distance
    }
}
