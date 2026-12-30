import Foundation
@testable import QueryLedger

enum Grounding {
    private struct Receipt {
        let item: String
        let day: String
        let cents: Int
    }

    private static func receipts(_ corpus: Corpus) throws -> [Receipt] {
        let labels = corpus.labels
        if corpus == .Legacy {
            guard labels.count == 4, let yesterday = PurchaseDay.offset(corpus.day, by: -1) else {
                throw LabError.invalid("Legacy seed")
            }
            return [
                Receipt(item: labels[0], day: corpus.day, cents: 800),
                Receipt(item: labels[1], day: corpus.day, cents: 700),
                Receipt(item: labels[2], day: corpus.day, cents: 400),
                Receipt(item: labels[3], day: yesterday, cents: 600)
            ]
        }

        // Cover both sides of the calendar boundaries used by the dialogue tests.
        let days = ["2025-12-31", "2026-01-01", "2026-05-01", "2026-05-31", "2026-06-01",
                    "2026-06-08", "2026-06-11", "2026-06-12", "2026-06-14", "2026-06-15",
                    "2026-06-16", "2026-06-17", corpus.day]
        var rows = [Receipt]()
        for (date, day) in days.enumerated() {
            for (item, label) in labels.enumerated() where (date + item) % 3 == 0 || date == days.count - 2 {
                let cents = 100 + ((item * 701 + date * 197) % 2589)
                rows.append(Receipt(item: label, day: day, cents: cents))
            }
        }
        return rows
    }

    /// Close the template before it is copied into independent dialogue stores.
    static func seed(_ corpus: Corpus, at url: URL) async throws -> [Purchase] {
        let rows = try receipts(corpus)
        let store = try LedgerStore(url: url)
        var expected = [UUID: Receipt]()
        let snapshot: LedgerSnapshot
        do {
            for row in rows {
                let amount = String(format: "%d.%02d", row.cents / 100, row.cents % 100)
                let draft = PurchaseDraft(id: UUID(), item: row.item, amount: amount,
                                          format: Corpus.format, paidDay: row.day)
                expected[draft.id] = row
                _ = try await store.submit(draft)
            }
            snapshot = try await store.confirmCurrency(Corpus.currency)
        } catch {
            await store.close()
            throw error
        }
        await store.close()
        guard snapshot.pending.isEmpty, snapshot.purchases.count == expected.count,
              snapshot.purchases.allSatisfy({ purchase in
                  guard let row = expected.removeValue(forKey: purchase.id) else { return false }
                  return purchase.item == row.item && purchase.paidDay == row.day
                      && purchase.amountMinor == Int64(row.cents) && purchase.currency == Corpus.currency
              }) else { throw LabError.invalid("Seed mismatch in \(corpus.rawValue)") }
        return snapshot.purchases
    }

    /// Verify the actual prediction independently of the expected dialogue frame.
    static func check(_ report: SpendingReport?, for query: SpendingQuery, purchases: [Purchase],
                      messages: [ChatMessage]) throws {
        let failure = LabError.invalid("Ungrounded \(query.metric.rawValue) reply")
        if query.metric == .clarify {
            guard query == .clarification, report == nil else { throw failure }
            return
        }
        let unfinished = messages.filter { message in
            message.unfinished && (query.from ?? "") <= message.input.day
                && message.input.day < (query.until ?? "9999-12-31")
        }.count
        let latest = purchases.max { $0.revision < $1.revision }
        guard let report, report.query == query, report.isHistorical,
              report.checkpoint.revision == (latest?.revision ?? 0),
              report.checkpoint.operationID == latest?.id,
              report.priceCards.isEmpty, report.pending.isEmpty, report.unfinishedCount == unfinished,
              (query.metric == .compare) == (query.against != nil) else { throw LabError.invalid("Incorrect source checkpoint or unfinished count for \(query.metric)") }

        let names = query.namedItems?.map(ItemName.identity)
        // This ledger has no edits. Revisions break same-day ties in receipt order.
        let matches = purchases.filter { row in
            (query.from.map { row.paidDay >= $0 } ?? true)
                && (query.until.map { row.paidDay < $0 } ?? true)
                && (names?.contains(ItemName.identity(row.item)) ?? true)
        }.sorted { ($0.paidDay, $0.revision) > ($1.paidDay, $1.revision) }
        let present = Set(matches.map { ItemName.identity($0.item) })
        let missing = (query.namedItems ?? []).filter { !present.contains(ItemName.identity($0)) }
        let selected: [Purchase]
        switch query.metric {
        case .first: selected = Array(matches.suffix(1))
        case .latest: selected = Array(matches.prefix(1))
        case .largest, .smallest:
            let prices = matches.map(\.amountMinor)
            let price = query.metric == .largest ? prices.max() : prices.min()
            selected = matches.filter { $0.amountMinor == price }
        default: selected = matches
        }

        let usd = Corpus.currency
        let sum = selected.reduce(Int64(0)) { $0 + $1.amountMinor }
        let totals = selected.isEmpty ? [:] : [usd: sum]
        var amounts = totals
        if let first = selected.first {
            switch query.metric {
            case .count, .exists: amounts = [:]
            case .largest, .smallest: amounts = [usd: first.amountMinor]
            case .average:
                // The synthetic sums are small enough for an independent floating point check.
                amounts = [usd: Int64((Double(sum) / Double(selected.count)).rounded(.toNearestOrEven))]
            default: break
            }
        }
        guard report.purchases == selected, Set(report.missing.map(ItemName.identity)) == Set(missing.map(ItemName.identity)),
              report.totals == totals, report.amounts == amounts else { throw failure }

        var differences = [LedgerCurrency: Int64]()
        if let against = query.against {
            guard let other = report.comparison, other.checkpoint == report.checkpoint else { throw failure }
            try check(other, for: against.query, purchases: purchases, messages: messages)
            if report.isComplete, other.isComplete, !selected.isEmpty, let before = other.totals[usd] {
                differences[usd] = sum - before
            }
        } else if report.comparison != nil {
            throw failure
        }
        guard report.differences == differences else { throw failure }
    }
}
