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

enum TrendInterval: String, CaseIterable, Sendable {
    case weekly = "Weekly", monthly = "Monthly", yearly = "Yearly"

    var noun: String {
        switch self {
        case .weekly: return "week"
        case .monthly: return "month"
        case .yearly: return "year"
        }
    }

    fileprivate var component: Calendar.Component {
        switch self {
        case .weekly: .weekOfYear
        case .monthly: .month
        case .yearly: .year
        }
    }
}

private struct TrendWindow {
    let interval: TrendInterval
    let start: String
    let last: String
    let through: String

    init(_ date: Date, interval: TrendInterval, calendar: Calendar, today: String) throws {
        guard let span = calendar.dateInterval(of: interval.component, for: date),
              calendar.component(.era, from: span.start) == 1,
              let end = calendar.date(byAdding: .day, value: -1, to: span.end)
        else { throw SpendingError.invalidRange }
        self.interval = interval
        start = PurchaseDay.key(span.start, zone: .gmt)
        last = PurchaseDay.key(end, zone: .gmt)
        through = min(last, today)
    }

    func end(_ limit: String?) -> String { min(through, limit ?? through) }
}

struct TrendPeriod: Identifiable, Sendable {
    let start: String
    let end: String
    let interval: TrendInterval
    let last: String
    var isPartial: Bool { end < last }
    let purchases: [Purchase]
    let pending: Int
    let paid: Int64?
    let quantity: Decimal?
    let rate: Decimal?
    var id: String { start }

    fileprivate init(_ window: TrendWindow, limit: String? = nil, entries: [TrendEntry],
                     unit: String? = nil, bill: Bool = false) throws {
        start = window.start
        end = window.end(limit)
        last = window.last
        interval = window.interval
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
    let periodIndex: Int
    let periods: [TrendPeriod]
    var selected: TrendPeriod { periods[periodIndex] }
    let current: TrendPeriod
    let previous: TrendPeriod
    let comparesFullPeriods: Bool
    let paceCutoff: (current: String, previous: String)?
    var delta: Int64? { current.difference(from: previous) }
    let unit: String?
    let changes: [TrendChange]
    let breakdown: TrendBreakdown?

    init(snapshot: LedgerSnapshot, today: String, currency: LedgerCurrency,
         scope: TrendScope = .all, periodIndex: Int = 5, interval: TrendInterval = .monthly,
         firstWeekday: Int = Calendar.current.firstWeekday, comparisonStart: String? = nil,
         fullBaseline: Bool = false) throws {
        guard (0..<6).contains(periodIndex), let anchor = PurchaseDay.date(today, zone: .gmt)
        else { throw SpendingError.invalidRange }
        self.currency = currency
        self.scope = scope
        self.periodIndex = periodIndex
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = firstWeekday
        // One extra period supplies the baseline for the oldest selection.
        let windows = try (-6...0).map { offset -> TrendWindow in
            guard let date = calendar.date(byAdding: interval.component, value: offset, to: anchor)
            else { throw SpendingError.invalidRange }
            return try TrendWindow(date, interval: interval, calendar: calendar, today: today)
        }
        let selectedWindow = windows[periodIndex + 1]
        var priorWindow = windows[periodIndex]
        // Overview, category, and item drill-down share the same baseline.
        // Standalone price history keeps its matched-date comparison.
        comparesFullPeriods = fullBaseline || scope.parent == .all || comparisonStart != nil
        if let comparisonStart {
            guard let date = PurchaseDay.date(comparisonStart, zone: .gmt) else {
                throw SpendingError.invalidRange
            }
            let custom = try TrendWindow(date, interval: interval, calendar: calendar, today: today)
            guard custom.start == comparisonStart, custom.last < selectedWindow.start else {
                throw SpendingError.invalidRange
            }
            priorWindow = custom
        }
        let range = min(windows[0].start, priorWindow.start)...today
        let key = scope.id
        let entries = Self.entries(in: snapshot, currency: currency, range: range).filter {
            switch scope {
            case .all: return true
            case .category: return $0.scope.category == scope.category
            case .item: return $0.scope.id == key
            }
        }
        // Pace stops at the same weekday or calendar date in both periods,
        // even when the totals above it include the entire earlier period.
        if periodIndex == 5, !(scope.isBill && interval == .monthly),
           let start = PurchaseDay.date(selectedWindow.start, zone: .gmt),
           let baseline = PurchaseDay.date(priorWindow.start, zone: .gmt),
           let distance = calendar.dateComponents([interval.component], from: baseline, to: start)
            .value(for: interval.component),
           let prior = calendar.date(byAdding: interval.component, value: -distance, to: anchor),
           let matched = calendar.date(byAdding: interval.component, value: distance, to: prior) {
            paceCutoff = (PurchaseDay.key(matched, zone: .gmt), PurchaseDay.key(prior, zone: .gmt))
        } else {
            paceCutoff = nil
        }
        let currentLimit = comparesFullPeriods ? nil : paceCutoff?.current
        let previousLimit = comparesFullPeriods ? nil : paceCutoff?.previous
        let now = selectedWindow.start...selectedWindow.end(currentLimit)
        let before = priorWindow.start...priorWindow.end(previousLimit)
        let compared = entries.filter { now.contains($0.day) || before.contains($0.day) }
        let measure = Self.unit(for: scope, in: compared.isEmpty ? entries : compared)
        unit = measure
        periods = try windows.dropFirst().map { try TrendPeriod($0, entries: entries, unit: measure, bill: scope.isBill) }
        current = try TrendPeriod(selectedWindow, limit: currentLimit, entries: entries, unit: measure, bill: scope.isBill)
        previous = try TrendPeriod(priorWindow, limit: previousLimit, entries: entries, unit: measure, bill: scope.isBill)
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
                    current: try TrendPeriod(selectedWindow, limit: currentLimit, entries: values),
                    previous: try TrendPeriod(priorWindow, limit: previousLimit, entries: values))
            }.sorted {
                if scope != .all {
                    let a = $0.current.paid ?? -1, b = $1.current.paid ?? -1
                    if a != b { return a > b }
                    let c = $0.previous.paid ?? -1, d = $1.previous.paid ?? -1
                    if c != d { return c > d }
                    return $0.scope.title.localizedStandardCompare($1.scope.title) == .orderedAscending
                }
                let a = $0.delta.map(abs) ?? -1, b = $1.delta.map(abs) ?? -1
                return a == b ? $0.scope.title.localizedStandardCompare($1.scope.title) == .orderedAscending : a > b
            }
        }
    }

    /// Browse one page of completed weeks or months at a time. Weeks belong
    /// to the year of their final day, even when they begin in December.
    func comparisonOptions(in snapshot: LedgerSnapshot, year: Int,
                           firstWeekday: Int = Calendar.current.firstWeekday) throws -> [TrendPeriod] {
        guard scope == .all || scope.parent == .all, (1...9999).contains(year),
              let priorDay = PurchaseDay.offset(current.start, by: -1) else { throw SpendingError.invalidRange }
        let interval = current.interval
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = firstWeekday
        let upper = interval == .yearly ? priorDay : min(priorDay, String(format: "%04d-12-31", year))
        guard let anchor = PurchaseDay.date(upper, zone: .gmt) else { throw SpendingError.invalidRange }
        let oldest = snapshot.purchases.lazy.filter { $0.currency == currency && (scope == .all || $0.category == scope.category) }
            .compactMap { Int($0.paidDay.prefix(4)) }.min() ?? year
        let limit = interval == .yearly ? max(6, calendar.component(.year, from: anchor) - oldest + 1) : 54
        var options = [TrendWindow]()
        for step in 0..<limit {
            guard let day = calendar.date(byAdding: interval.component, value: -step, to: anchor),
                  calendar.component(.era, from: day) == 1 else { break }
            let window = try TrendWindow(day, interval: interval, calendar: calendar, today: priorDay)
            if window.last > upper { continue }
            if interval != .yearly && Int(window.last.prefix(4)) != year { break }
            options.append(window)
        }
        guard let first = options.last else { return [] }
        let rows = Self.entries(in: snapshot, currency: currency, range: first.start...upper)
            .filter { scope == .all || $0.scope.category == scope.category }
        // Partition once so an older account doesn't rescan every receipt for each week.
        let buckets = Dictionary(grouping: rows) { row -> String in
            switch interval {
            case .yearly: return String(row.day.prefix(4)) + "-01-01"
            case .monthly: return String(row.day.prefix(7)) + "-01"
            case .weekly:
                return options.first { $0.start <= row.day }?.start ?? ""
            }
        }
        return try options.map { try TrendPeriod($0, entries: buckets[$0.start, default: []]) }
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
