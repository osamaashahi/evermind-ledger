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

        var day: String {
            switch self {
            case .purchase(let p): return p.paidDay
            case .missing(let message, _), .review(let message): return message.input.day
            case .currency(let d): return d.paidDay
            }
        }

        var isPending: Bool {
            if case .purchase = self { return false }
            return true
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
            try? entries.compactMap { entry -> Purchase? in
                if case .purchase(let purchase) = entry { return purchase }
                return nil
            }.subtotals()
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

    /// Keep the seven most recent dates anchored to today when possible.
    static func strip(selected: String, today: String) -> [String] {
        let start = PurchaseDay.offset(today, by: -6) ?? today
        let end = selected >= start && selected <= today ? today : selected
        return (-6...0).compactMap { PurchaseDay.offset(end, by: $0) }
    }
}
