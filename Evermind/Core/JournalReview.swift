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
    /// Offer the experiment only for a substantial, unmatched payment. This is
    /// a suggestion, not a classification of the purchase as non-recurring.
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
        let current: Int64
        let previous: Int64
    }

    var pace: [PacePoint] {
        guard selected.isPartial, !scope.isBill, delta != nil,
              let count = Int(current.end.suffix(2)), count > 1,
              previous.end.suffix(2) == current.end.suffix(2) else { return [] }
        func running(_ period: TrendPeriod) -> [Int64] {
            var amounts = [Int64](repeating: 0, count: count)
            for p in period.purchases {
                if let d = Int(p.paidDay.suffix(2)), (1...count).contains(d) {
                    amounts[d - 1] += p.amountMinor
                }
            }
            for i in 1..<count { amounts[i] += amounts[i - 1] }
            return amounts
        }
        let a = running(current), b = running(previous)
        return a.indices.map { PacePoint(id: $0 + 1, current: a[$0], previous: b[$0]) }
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
