import Foundation

enum TrendScope: Hashable, Identifiable, Sendable {
    case all
    case category(ExpenseCategory)
    case item(ExpenseCategory, String, String?)

    // Retain original spelling for display and match the price book's product identity.
    var id: Self {
        guard case let .item(category, name, variety) = self else { return self }
        return .item(category, ItemName.identity(name), variety.map(ItemName.key))
    }

    var title: String {
        switch self {
        case .all: return "All spending"
        case .category(let category): return category.title
        case let .item(_, name, variety): return variety.map { name + " · " + $0 } ?? name
        }
    }

    var category: ExpenseCategory? {
        switch self {
        case .all: return nil
        case .category(let value), .item(let value, _, _): return value
        }
    }

    var parent: Self? {
        switch self {
        case .all: return nil
        case .category: return .all
        case .item(let value, _, _): return .category(value)
        }
    }

    var isElectricity: Bool {
        guard case .item(_, let name, _) = self else { return false }
        return LedgerQuantity.isElectricity(name)
    }

    var isBill: Bool {
        guard case .item(let category, let name, _) = self else { return false }
        let key = ItemName.key(name)
        return isElectricity || (category == .utilities &&
            (key.hasSuffix(" bill") || ["internet", "broadband", "wifi", "wi fi"].contains(key)))
    }
}

private struct TrendEntry {
    let day: String
    let scope: TrendScope
    let purchase: Purchase?
}

private struct TrendMonth {
    let start: String
    let days: Int
    let through: Int

    init(_ date: Date, calendar: Calendar, cutoff: Int? = nil) throws {
        start = PurchaseDay.key(date, zone: .gmt)
        guard let count = calendar.range(of: .day, in: .month, for: date)?.count,
              calendar.component(.era, from: date) == 1 else { throw SpendingError.invalidRange }
        days = count
        through = min(cutoff ?? count, count)
    }

    func end(_ limit: Int? = nil) -> String {
        String(start.prefix(8)) + String(format: "%02d", min(through, limit ?? through))
    }
}

struct TrendPeriod: Identifiable, Sendable {
    let start: String
    let end: String
    let isPartial: Bool
    let purchases: [Purchase]
    let pending: Int
    let paid: Int64?
    let quantity: Decimal?
    let rate: Decimal?
    var id: String { start }

    fileprivate init(_ month: TrendMonth, limit: Int? = nil, entries: [TrendEntry],
                     unit: String? = nil, bill: Bool = false) throws {
        start = month.start
        end = month.end(limit)
        isPartial = min(limit ?? month.through, month.through) < month.days
        let dates = start...end
        let matches = entries.filter { dates.contains($0.day) }
        purchases = matches.compactMap(\.purchase)
        pending = matches.count - purchases.count
        // Empty means no recorded payment. A zero would imply evidence of savings.
        paid = try purchases.subtotals().values.first
        guard let paid, let unit, !bill || purchases.count == 1 else {
            quantity = nil
            rate = nil
            return
        }
        var total = Decimal.zero
        for row in purchases {
            guard let value = row.quantity.flatMap(LedgerQuantity.parse), value.per == unit else {
                quantity = nil
                rate = nil
                return
            }
            total += value.normalized
        }
        quantity = total
        rate = Decimal(paid) / total
    }

    func difference(from previous: Self) -> Int64? {
        guard let paid, let other = previous.paid else { return nil }
        return paid - other
    }
}

struct TrendChange: Identifiable, Sendable {
    let scope: TrendScope
    let current: TrendPeriod
    let previous: TrendPeriod
    var delta: Int64? { current.difference(from: previous) }
    var id: TrendScope { scope.id }
}

struct TrendBreakdown: Sendable {
    let usage: Int64
    let cost: Int64

    // Symmetric decomposition attributes half the interaction to each factor.
    // Round once in minor units and assign the remainder to effective cost.
    fileprivate init?(current: TrendPeriod, previous: TrendPeriod) {
        guard current.pending == 0, previous.pending == 0,
              let difference = current.difference(from: previous),
              let now = current.quantity, let then = previous.quantity,
              let rate = current.rate, let oldRate = previous.rate else { return nil }
        var effect = (now - then) * (rate + oldRate) / 2
        var rounded = Decimal()
        NSDecimalRound(&rounded, &effect, 0, .bankers)
        let residual = Decimal(difference) - rounded
        guard rounded.magnitude <= Decimal(Int64.max), residual.magnitude <= Decimal(Int64.max) else { return nil }
        usage = NSDecimalNumber(decimal: rounded).int64Value
        cost = NSDecimalNumber(decimal: residual).int64Value
    }
}

struct SpendingTrends: Sendable {
    let currency: LedgerCurrency
    let scope: TrendScope
    let month: Int
    let months: [TrendPeriod]
    var selected: TrendPeriod { months[month] }
    let current: TrendPeriod
    let previous: TrendPeriod
    var delta: Int64? { current.difference(from: previous) }
    let unit: String?
    let changes: [TrendChange]
    let breakdown: TrendBreakdown?

    init(snapshot: LedgerSnapshot, today: String, currency: LedgerCurrency,
         scope: TrendScope = .all, month: Int = 5, excluding: UUID? = nil) throws {
        guard (0..<6).contains(month), PurchaseDay.date(today, zone: .gmt) != nil,
              let first = PurchaseDay.date(String(today.prefix(8)) + "01", zone: .gmt),
              let day = Int(today.suffix(2)) else { throw SpendingError.invalidRange }
        self.currency = currency
        self.scope = scope
        self.month = month
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        // A seventh, hidden month supplies the baseline for the first month.
        let windows = try (-6...0).map { offset -> TrendMonth in
            guard let date = calendar.date(byAdding: .month, value: offset, to: first)
            else { throw SpendingError.invalidRange }
            return try TrendMonth(date, calendar: calendar, cutoff: offset == 0 ? day : nil)
        }
        let selectedMonth = windows[month + 1], previousMonth = windows[month]
        let range = windows[0].start...today
        let key = scope.id
        let entries = Self.entries(in: snapshot, currency: currency, range: range).filter {
            if let excluding, $0.purchase?.id == excluding { return false }
            switch scope {
            case .all: return true
            case .category: return $0.scope.category == scope.category
            case .item: return $0.scope.id == key
            }
        }
        // Bills are discrete payments that may arrive on different dates. A bill
        // paid on the 18th remains visible when the next month is only 12 days old.
        let cutoff = month == 5 && !scope.isBill ? min(day, previousMonth.days) : nil
        let now = selectedMonth.start...selectedMonth.end(cutoff)
        let before = previousMonth.start...previousMonth.end(cutoff)
        let compared = entries.filter { now.contains($0.day) || before.contains($0.day) }
        let measure = Self.unit(for: scope, in: compared.isEmpty ? entries : compared)
        unit = measure
        months = try windows.dropFirst().map { try TrendPeriod($0, entries: entries, unit: measure, bill: scope.isBill) }
        current = try TrendPeriod(selectedMonth, limit: cutoff, entries: entries, unit: measure, bill: scope.isBill)
        previous = try TrendPeriod(previousMonth, limit: cutoff, entries: entries, unit: measure, bill: scope.isBill)
        breakdown = TrendBreakdown(current: current, previous: previous)

        if case .item = scope {
            changes = []
        } else {
            let groups = Dictionary(grouping: compared.filter { $0.scope != .all }) { entry in
                scope == .all ? entry.scope.parent ?? .all : entry.scope.id
            }
            changes = try groups.map { key, values in
                let label = scope == .all ? key : values[0].scope
                return TrendChange(scope: label,
                    current: try TrendPeriod(selectedMonth, limit: cutoff, entries: values),
                    previous: try TrendPeriod(previousMonth, limit: cutoff, entries: values))
            }.sorted {
                let a = $0.delta.map(abs) ?? -1, b = $1.delta.map(abs) ?? -1
                return a == b ? $0.scope.title.localizedStandardCompare($1.scope.title) == .orderedAscending : a > b
            }
        }
    }

    static func currencies(in snapshot: LedgerSnapshot) -> [LedgerCurrency] {
        var choices = Set(snapshot.purchases.map(\.currency))
        for message in snapshot.messages where message.unfinished || message.parts.contains(where: \.needsPrice) {
            if let value = message.currency ?? message.input.currencyHint { choices.insert(value) }
        }
        if let value = snapshot.currency { choices.insert(value) }
        return choices.sorted {
            if $0 == snapshot.currency || $1 == snapshot.currency { return $1 != snapshot.currency }
            return $0.code < $1.code
        }
    }

    static func scopes(in snapshot: LedgerSnapshot, currency: LedgerCurrency) -> [TrendScope] {
        var names = [TrendScope: TrendScope]()
        for entry in entries(in: snapshot, currency: currency) {
            guard let parent = entry.scope.parent else { continue }
            names[parent] = parent
            if names[entry.scope.id] == nil { names[entry.scope.id] = entry.scope }
        }
        return [.all] + names.values.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func unit(for scope: TrendScope, in entries: [TrendEntry]) -> String? {
        guard case .item = scope else { return nil }
        if scope.isElectricity { return "kWh" }
        let units = Set(entries.compactMap { $0.purchase?.quantity.flatMap(LedgerQuantity.parse)?.per })
        return units.count == 1 ? units.first : nil
    }

    private static func entries(in snapshot: LedgerSnapshot, currency: LedgerCurrency,
                                range: ClosedRange<String>? = nil) -> [TrendEntry] {
        func includes(_ day: String) -> Bool { range?.contains(day) ?? true }
        var entries = snapshot.purchases.compactMap { row -> TrendEntry? in
            guard row.currency == currency, includes(row.paidDay) else { return nil }
            return TrendEntry(day: row.paidDay, scope: .item(row.category, row.item, row.variety), purchase: row)
        }
        var bindings = [UUID: LedgerCurrency]()
        for message in snapshot.messages {
            let bound = message.currency ?? message.input.currencyHint ?? snapshot.currency
            if !snapshot.pending.isEmpty, let bound {
                for part in message.parts {
                    if let id = part.operationID { bindings[id] = bound }
                }
            }
            guard bound == currency || bound == nil else { continue }
            if message.unfinished && includes(message.input.day) {
                entries.append(TrendEntry(day: message.input.day, scope: .all, purchase: nil))
            }
            for part in message.parts where part.needsPrice {
                let day = part.paidDay ?? message.input.day
                if includes(day) {
                    let scope = TrendScope.item(.suggested(for: part.item), part.item, part.variety)
                    entries.append(TrendEntry(day: day, scope: scope, purchase: nil))
                }
            }
        }
        for draft in snapshot.pending where includes(draft.paidDay) {
            let bound = bindings[draft.id] ?? snapshot.currency
            guard bound == currency || bound == nil else { continue }
            entries.append(TrendEntry(day: draft.paidDay,
                                      scope: .item(draft.category, draft.item, draft.variety), purchase: nil))
        }
        return entries
    }
}
