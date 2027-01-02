import Foundation

/// A read model over the same receipts and payments used by conversations.
/// Open prices and drafts can appear alongside a payment but never contribute money.
struct Daybook {
    enum Entry: Identifiable {
        case purchase(Purchase)
        case missing(ChatMessage, ChatPart)
        case currency(PurchaseDraft)
        case review(ChatMessage)

        var id: String {
            switch self {
            case .purchase(let p): return "paid-\(p.id)"
            case .missing(_, let part): return "open-\(part.id)"
            case .currency(let d): return "currency-\(d.id)"
            case .review(let m): return "review-\(m.id)"
            }
        }

        var item: String {
            switch self {
            case .purchase(let p): return p.item
            case .missing(_, let part): return part.item
            case .currency(let d): return d.item
            case .review(let m): return m.automaticTitle
            }
        }

        var quantity: String? {
            switch self {
            case .purchase(let p): return p.quantity
            case .missing(_, let part): return part.quantity
            case .currency(let d): return d.quantity
            case .review: return nil
            }
        }

        var shop: String? {
            switch self {
            case .purchase(let p): return p.shop
            case .missing(_, let part): return part.shop
            case .currency(let d): return d.shop
            case .review: return nil
            }
        }

        var variety: String? {
            switch self {
            case .purchase(let p): return p.variety
            case .missing(_, let part): return part.variety
            case .currency(let d): return d.variety
            case .review: return nil
            }
        }

        var day: String {
            switch self {
            case .purchase(let p): return p.paidDay
            case .missing(let message, let part): return part.paidDay ?? message.input.day
            case .review(let message): return message.input.day
            case .currency(let d): return d.paidDay
            }
        }

        var purchase: Purchase? {
            if case .purchase(let value) = self { return value }
            return nil
        }

        var isPending: Bool { purchase == nil }

        func wasEdited(in snapshot: LedgerSnapshot) -> Bool {
            guard let purchase, let history = snapshot.editHistory[purchase.id] else { return false }
            // Completing a blank detail is not a correction. Walk adjacent
            // revisions so later additions cannot hide a previous correction.
            var newer = purchase
            for old in history.reversed() {
                if old.item != newer.item || old.paidDay != newer.paidDay ||
                    old.amountMinor != newer.amountMinor || old.currency != newer.currency ||
                    (old.quantity != nil && old.quantity != newer.quantity) ||
                    (old.shop != nil && old.shop != newer.shop) ||
                    (old.variety != nil && old.variety != newer.variety) ||
                    (old.categoryOverride != newer.categoryOverride && old.category != newer.category) {
                    return true
                }
                newer = old
            }
            return false
        }

        func recorded(in snapshot: LedgerSnapshot) -> Int64? {
            switch self {
            case .purchase(let p): return snapshot.recordedMS[p.id]
            case .review(let m), .missing(let m, _): return m.receivedMS
            case .currency: return nil
            }
        }
    }

    struct Day: Identifiable {
        var id: String
        var entries: [Entry]
        var pending: Int { entries.filter(\.isPending).count }
        var totals: [LedgerCurrency: Int64]? {
            try? entries.lazy.compactMap(\.purchase).subtotals()
        }
    }

    /// Keep only the row ID and location. If a deletion removes the top
    /// row, restore the next row at that location or the closest date.
    struct Position {
        let id: String
        private let date: String?
        private let offset: Int?

        init(_ id: String, in group: Day? = nil) {
            self.id = id
            date = group?.id
            offset = group?.entries.firstIndex { $0.id == id }
        }

        func target(in days: [Day]) -> String? {
            guard let date else { return id }
            guard let group = days.first(where: { $0.id == date }) else {
                return days.first(where: { $0.id < date })?.id ?? days.last?.id
            }
            guard let offset else { return group.id }
            guard !group.entries.isEmpty else { return nil }
            if group.entries.contains(where: { $0.id == id }) { return id }
            return group.entries[min(offset, group.entries.count - 1)].id
        }
    }

    /// The same scope drives the timeline, totals and drill-downs. A shop or
    /// partial item search must not turn into a whole-item spending query.
    struct Scope: Equatable {
        var text = ""
        var filter = SpendingFilter()

        static func week(ending day: String) -> Self {
            var scope = Self()
            scope.filter.period = .range
            scope.filter.first = PurchaseDay.offset(day, by: -6) ?? day
            scope.filter.last = day
            return scope
        }

        func narrowed(to category: ExpenseCategory) -> Self {
            var result = self
            result.filter.selection = .category(category)
            return result
        }
    }

    func matching(_ scope: Scope) -> Search {
        guard let query = try? scope.filter.query() else { return Search(days: []) }
        let candidates = search(scope.text) ?? Search(days: days)
        let names = query.namedItems.map { Set($0.map(ItemName.identity)) }
        let groups = candidates.days.compactMap { day -> Day? in
            guard query.includes(day: day.id) else { return nil }
            let entries = day.entries.filter { entry in
                if let category = query.items.category {
                    if case .currency(let draft) = entry { return draft.category == category }
                    return (entry.purchase?.category ?? .suggested(for: entry.item)) == category
                }
                if case .variants(let base, _) = query.items, entry.isPending {
                    return GroceryRecall.contains(entry.item, for: base)
                }
                return names?.contains(ItemName.identity(entry.item)) ?? true
            }
            return entries.isEmpty ? nil : Day(id: day.id, entries: entries)
        }
        return Search(days: groups, includesPartialMatches: candidates.includesPartialMatches)
    }

    struct Search {
        var purchases: [Purchase] { days.flatMap { $0.entries.compactMap(\.purchase) } }

        let days: [Day]
        var includesPartialMatches = false
        var pending: Int { days.reduce(0) { $0 + $1.pending } }
        var totals: [LedgerCurrency: Int64]? {
            try? days.lazy.flatMap(\.entries).compactMap(\.purchase).subtotals()
        }
    }

    let days: [Day]
    let activeDays: Set<String>
    var unfinished: [Day] {
        days.compactMap { day in
            let open = day.entries.filter(\.isPending)
            return open.isEmpty ? nil : Day(id: day.id, entries: open)
        }
    }

    init(_ snapshot: LedgerSnapshot) {
        var entries = snapshot.pending.map(Entry.currency)
        for message in snapshot.messages.reversed() {
            if message.unfinished {
                entries.append(.review(message))
            } else {
                for part in message.parts where part.needsPrice {
                    entries.append(.missing(message, part))
                }
            }
        }
        entries += snapshot.purchases.map(Entry.purchase)
        let grouped = Dictionary(grouping: entries, by: \.day)
        activeDays = Set(grouped.keys)
        days = grouped.keys.sorted(by: >).map { key in
            let rows = grouped[key, default: []].sorted {
                ($0.recorded(in: snapshot) ?? .max) > ($1.recorded(in: snapshot) ?? .max)
            }
            return Day(id: key, entries: rows)
        }
    }

    func day(_ key: String) -> Day {
        days.first { $0.id == key } ?? Day(id: key, entries: [])
    }

    /// Keep the journal's dates and row order. Both daily and overall totals are
    /// computed from the matching rows, including only committed purchases.
    func search(_ text: String) -> Search? {
        let term = ItemName.key(text)
        guard !term.isEmpty else { return nil }
        let spellings = ItemName.spellings(term)
        let matches = days.compactMap { day -> Day? in
            let rows = day.entries.filter { entry in
                let key = ItemName.key(entry.item)
                if key.localizedStandardContains(term) || spellings.contains(key) { return true }
                guard entry.variety != nil || entry.shop != nil else { return false }
                let details = [entry.item, entry.variety, entry.shop].compactMap { $0 }.joined(separator: " ")
                return ItemName.key(details).localizedStandardContains(term)
            }
            return rows.isEmpty ? nil : Day(id: day.id, entries: rows)
        }
        let partial = matches.contains { day in
            day.entries.contains { entry in
                !spellings.contains(ItemName.key(entry.item)) &&
                    entry.shop.map(ItemName.key) != term && entry.variety.map(ItemName.key) != term
            }
        }
        return Search(days: matches, includesPartialMatches: partial)
    }

    /// Keep the seven most recent dates anchored to today when possible.
    static func strip(selected: String, today: String) -> [String] {
        let start = PurchaseDay.offset(today, by: -6) ?? today
        let end = selected >= start && selected <= today ? today : selected
        return (-6...0).compactMap { PurchaseDay.offset(end, by: $0) }
    }
}
