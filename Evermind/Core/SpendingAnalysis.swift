import Foundation

extension SpendingQuery {
    /// Keep the actual contributing rows. Select extrema independently for
    /// each currency and retain ties, without inventing an exchange rate.
    func contributions(_ matches: [Purchase]) -> [Purchase] {
        switch metric {
        case .unitPrice:
            guard let newest = matches.first(where: { $0.unitPrice != nil }),
                  let rate = newest.unitPrice else { return [] }
            return Array(matches.lazy.filter {
                $0.currency == newest.currency && $0.unitPrice?.per == rate.per
            }.prefix(2))
        case .latest: return Array(matches.prefix(1))
        case .first: return Array(matches.suffix(1))
        case .largest, .smallest:
            var best = [LedgerCurrency: Int64]()
            for row in matches {
                let current = best[row.currency] ?? row.amountMinor
                best[row.currency] = metric == .largest ? max(current, row.amountMinor) : min(current, row.amountMinor)
            }
            return matches.filter { best[$0.currency] == $0.amountMinor }
        default: return matches
        }
    }
}

extension SpendingReport {
    /// Derived only from the frozen operands. Amounts stay in integer minor
    /// units. An average is rounded once, ties to even, for display only.
    var amounts: [LedgerCurrency: Int64] {
        switch query.metric {
        case .average:
            let counts = Dictionary(grouping: purchases, by: \.currency).mapValues { Int64($0.count) }
            var result = [LedgerCurrency: Int64]()
            for (currency, total) in totals {
                guard let count = counts[currency], count > 0 else { continue }
                let (whole, fraction) = total.quotientAndRemainder(dividingBy: count)
                let up = fraction > count - fraction || (fraction == count - fraction && !whole.isMultiple(of: 2))
                result[currency] = up ? whole + 1 : whole
            }
            return result
        case .largest, .smallest:
            var result = [LedgerCurrency: Int64]()
            for purchase in purchases { result[purchase.currency] = purchase.amountMinor }
            return result
        case .count, .exists, .clarify, .unitPrice: return [:]
        default: return totals
        }
    }

    /// Don’t call a missing price a saving. Only compare amounts actually
    /// recorded in the same currency on both sides.
    var differences: [LedgerCurrency: Int64] {
        guard let other = comparison, isComplete, other.isComplete else { return [:] }
        var values = [LedgerCurrency: Int64]()
        for (currency, total) in totals {
            if let before = other.totals[currency] { values[currency] = total - before }
        }
        return values
    }
}
