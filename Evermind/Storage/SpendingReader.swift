#if canImport(SQLite3)
import Foundation

extension LedgerStore {
    /// The same snapshot as active purchases, in one pass across all edits.
    /// A void also supersedes a revision, so its last paid details are still
    /// available in chat even when the expense has left the current ledger.
    func editHistory() throws -> [UUID: [Purchase]] {
        let previous = try database.rows("""
            SELECT r.payment_id, l.line_id, r.seq, l.raw_label, r.total_minor,
                   r.code, r.scale, r.paid_day
            FROM revisions next
            JOIN revisions r ON r.seq = next.replaces
            JOIN lines l ON l.revision = r.seq
            ORDER BY r.seq
            """, read: Self.purchase)
        return Dictionary(grouping: previous, by: \.id)
    }

    /// Each report observes one WAL snapshot. Its purchases are the actual
    /// operands of its totals, including the revision IDs used for drill-down.
    func spending(_ request: SpendingQuery, through cutoff: SpendingCheckpoint? = nil) throws -> SpendingReport {
        let scope = try request.validated()
        return try database.transaction(write: false) {
            let checkpoint = try checkedCheckpoint(cutoff)
            let names = scope.namedItems
            let alternatives = names?.flatMap(ItemName.spellings)
            let encoded = try alternatives.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
            let matches = try database.rows(Self.matchedPurchases, [
                .integer(checkpoint.revision),
                scope.from.map(SQLValue.text) ?? .null,
                scope.until.map(SQLValue.text) ?? .null,
                encoded.map(SQLValue.text) ?? .null
            ], read: Self.purchase)
            let totals = try matches.subtotals()
            let work = try cutoff == nil ? outstanding(in: scope) : Outstanding()
            var covered = Set(matches.map { ItemName.identity($0.item) })
            covered.formUnion(work.names)
            let missing = (names ?? []).filter { !covered.contains(ItemName.identity($0)) }
            return SpendingReport(query: scope, checkpoint: checkpoint, purchases: matches, totals: totals,
                                  pending: work.drafts, missing: missing, unfinishedCount: work.unknown,
                                  isHistorical: cutoff != nil, priceCards: work.cards)
        }
    }

    // A successor outside the selected dates or with a different label still
    // supersedes the old purchase. Only a typed .all binds NULL for names.
    private static let matchedPurchases = """
        SELECT r.payment_id, l.line_id, r.seq, l.raw_label, r.total_minor,
               r.code, r.scale, r.paid_day
        FROM revisions r JOIN lines l ON l.revision = r.seq
        WHERE r.seq <= ?1
          AND NOT EXISTS (SELECT 1 FROM revisions n WHERE n.replaces = r.seq AND n.seq <= ?1)
          AND (?2 IS NULL OR r.paid_day >= ?2)
          AND (?3 IS NULL OR r.paid_day < ?3)
          AND (?4 IS NULL OR l.item_key IN (SELECT value FROM json_each(?4)))
        ORDER BY r.paid_day DESC, r.seq DESC
        """

    private func checkedCheckpoint(_ cutoff: SpendingCheckpoint?) throws -> SpendingCheckpoint {
        guard let token = try database.strings("SELECT token FROM ledger_identity WHERE singleton = 1").first
        else { throw LedgerError.damaged }
        let sql = """
            SELECT seq, operation_id FROM revisions
            WHERE (?1 IS NULL OR seq = ?1) ORDER BY seq DESC LIMIT 1
            """
        let row = try database.rows(sql, [cutoff.map { .integer($0.revision) } ?? .null]) {
            try SpendingCheckpoint(storeToken: token, revision: $0.integer(0), operationID: $0.id(1))
        }.first
        let actual = row ?? SpendingCheckpoint(storeToken: token, revision: 0, operationID: nil)
        if let cutoff, cutoff != actual { throw SpendingError.unknownCheckpoint }
        return actual
    }

    private struct Outstanding {
        var drafts: [PurchaseDraft] = []
        var cards: [String] = []
        var names: Set<String> = []
        var unknown = 0
    }

    /// Pending changes can affect both their proposed scope and the scope
    /// of the revision under review. Never count a draft as confirmed money.
    private func outstanding(in scope: SpendingQuery) throws -> Outstanding {
        let selected = scope.namedItems.map { Set($0.map(ItemName.identity)) }
        func matches(_ name: String, _ day: String) -> Bool {
            scope.includes(day: day) && (selected?.contains(ItemName.identity(name)) ?? true)
        }
        var work = Outstanding()
        _ = try database.rows("""
            SELECT m.operation_id, coalesce(m.draft, ''), coalesce(l.raw_label, ''), coalesce(old.paid_day, '')
            FROM unfinished_receipts u JOIN receipts m USING (operation_id)
            LEFT JOIN revisions old ON old.seq = m.target
            LEFT JOIN lines l ON l.revision = old.seq
            ORDER BY m.rowid
            """) { row in
            let body = try row.text(1)
            let oldLabel = try row.text(2)
            let oldDay = try row.text(3)
            let oldMatches = !oldLabel.isEmpty && matches(oldLabel, oldDay)
            if body.isEmpty {
                if oldLabel.isEmpty || oldMatches { work.unknown += 1 }
                return
            }
            let draft = try Self.decodeSource(body, id: row.id(0))
            let newMatches = matches(draft.item, draft.paidDay)
            guard newMatches || oldMatches else { return }
            if newMatches { work.names.insert(ItemName.identity(draft.item)) }
            if oldMatches { work.names.insert(ItemName.identity(oldLabel)) }
            work.drafts.append(draft)
        }
        _ = try database.rows("""
            SELECT p.item,json_extract(m.input,'$.day') FROM chat_parts p JOIN chat_messages m ON m.id=p.message_id
            WHERE p.operation_id IS NULL AND p.discarded=0 ORDER BY m.rowid,p.position
            """) { row in
            let name = try row.text(0)
            if try matches(name, row.text(1)) {
                work.cards.append(name)
                work.names.insert(ItemName.identity(name))
            }
        }
        for day in try database.strings("""
            SELECT json_extract(input,'$.day') FROM chat_messages WHERE state IN ('received','processing','review')
            """) where scope.includes(day: day) { work.unknown += 1 }
        return work
    }

    /// Start at the exact cited revision. Later changes must never replace
    /// its evidence, even if the same payment is renamed, moved or voided.
    func source(for purchase: Purchase) throws -> [PurchaseSource] {
        try database.transaction(write: false) {
            let history = try database.rows("""
                WITH RECURSIVE chain(seq, replaces) AS (
                    SELECT seq, replaces FROM revisions WHERE seq = ?1 AND payment_id = ?2
                    UNION ALL
                    SELECT p.seq, p.replaces FROM revisions p JOIN chain c ON p.seq = c.replaces
                )
                SELECT r.payment_id, l.line_id, r.seq, l.raw_label, r.total_minor, r.code, r.scale,
                       r.paid_day, m.operation_id, m.draft, m.received_ms, m.time_zone,
                       coalesce(prior.draft, ''),coalesce(json_extract(msg.input,'$.text'),''),coalesce(part.reply_text,'')
                FROM chain c
                JOIN revisions r ON r.seq = c.seq
                JOIN lines l ON l.revision = r.seq
                JOIN receipts m ON m.operation_id = r.operation_id
                LEFT JOIN chat_parts part ON part.operation_id = r.payment_id
                LEFT JOIN chat_messages msg ON msg.id = part.message_id
                LEFT JOIN discarded d ON d.operation_id = json_extract(m.draft, '$.priorDraftID')
                LEFT JOIN receipts prior ON prior.operation_id = d.operation_id
                ORDER BY r.seq DESC
                """, [.integer(purchase.revision), .id(purchase.id)]) { row in
                let revision = try Self.purchase(row)
                let draft = try Self.decodeSource(row.text(9), id: row.id(8))
                guard revision.id == purchase.id, revision.lineID == purchase.lineID,
                      revision.item == draft.item, revision.paidDay == draft.paidDay,
                      try draft.minorUnits(in: revision.currency) == revision.amountMinor
                else { throw SpendingError.unavailableSource }
                let prior = try draft.priorDraftID.map { id in
                    let earlier = try Self.decodeSource(row.text(12), id: id)
                    guard draft.id == revision.id, earlier.priorDraftID == nil,
                          draft.item == earlier.item, draft.paidDay == earlier.paidDay,
                          draft.format == earlier.format, draft.amount != earlier.amount
                    else { throw SpendingError.unavailableSource }
                    return earlier
                }
                let original = try row.text(13)
                let reply = try row.text(14)
                return try PurchaseSource(purchase: revision, draft: draft, priorDraft: prior,
                                          receivedMS: row.integer(10), timeZone: row.text(11),
                                          originalText: original.isEmpty ? nil : original,
                                          replyText: reply.isEmpty ? nil : reply)
            }
            guard history.first?.purchase == purchase, history.last?.draft.id == purchase.id
            else { throw SpendingError.unavailableSource }
            return history
        }
    }

    private static func decodeSource(_ json: String, id: UUID) throws -> PurchaseDraft {
        guard let value = try? JSONDecoder().decode(PurchaseDraft.self, from: Data(json.utf8)),
              value.id == id else { throw LedgerError.damaged }
        return value
    }
}
#endif
