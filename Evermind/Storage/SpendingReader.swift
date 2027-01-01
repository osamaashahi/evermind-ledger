#if canImport(SQLite3)
import Foundation

extension LedgerStore {
    /// The same snapshot as active purchases, in one pass across all edits.
    /// A void also supersedes a revision, so its last paid details are still
    /// available in chat even when the expense has left the current ledger.
    func editHistory() throws -> [UUID: [Purchase]] {
        let previous = try database.rows("""
            SELECT r.payment_id, l.line_id, r.seq, l.raw_label, r.total_minor,
                   r.code, r.scale, r.paid_day, l.quantity_decimal, l.unit, \(Self.receiptLabels)
            FROM revisions next
            JOIN revisions r ON r.seq = next.replaces
            JOIN lines l ON l.revision = r.seq
            JOIN receipts current ON current.operation_id = r.operation_id
            ORDER BY r.seq
            """, read: Self.purchase)
        return Dictionary(grouping: previous, by: \.id)
    }

    /// Each report observes one WAL snapshot. Its purchases are the actual
    /// operands of its totals, including the revision IDs used for drill-down.
    func spending(_ request: SpendingQuery, through cutoff: SpendingCheckpoint? = nil) throws -> SpendingReport {
        let scope = try request.validated()
        return try database.transaction(write: false) {
            try reports(scope, through: cutoff)
        }
    }

    /// Both sides share a transaction, so an edit can never land between them.
    private func reports(_ query: SpendingQuery, through cutoff: SpendingCheckpoint? = nil,
                         excluding question: UUID? = nil) throws -> SpendingReport {
        var result = try report(query, through: cutoff, excluding: question)
        if let other = query.against {
            result.reference = .report(try report(other.query, through: cutoff, excluding: question))
        }
        return result
    }

    /// Called in the caller's transaction. Don't count the question itself
    /// as a still-unprocessed expense while saving its answer.
    private func report(_ scope: SpendingQuery, through cutoff: SpendingCheckpoint? = nil,
                        excluding question: UUID? = nil) throws -> SpendingReport {
        let checkpoint = try checkedCheckpoint(cutoff)
        let names = scope.namedItems
        let alternatives = names?.flatMap(ItemName.spellings)
        let rows = try database.rows(Self.matchedPurchases, [
            .integer(checkpoint.revision),
            scope.from.map(SQLValue.text) ?? .null,
            scope.until.map(SQLValue.text) ?? .null,
            try alternatives.map(Self.json) ?? .null
        ], read: Self.purchase)
        // Filter before selecting latest/largest or adding money. A category
        // can include two different classifications for the same item name.
        let matches = scope.items.category.map { category in rows.filter { $0.category == category } } ?? rows
        let selected = scope.contributions(matches)
        let totals = try selected.subtotals()
        let work = try cutoff == nil ? outstanding(in: scope, excluding: question) : Outstanding()
        var covered = Set(matches.map { ItemName.identity($0.item) })
        covered.formUnion(work.names)
        let missing: [String]
        if case .variants(let name, _) = scope.items {
            missing = covered.isEmpty ? [name] : []
        } else {
            missing = (names ?? []).filter { !covered.contains(ItemName.identity($0)) }
        }
        return SpendingReport(query: scope, checkpoint: checkpoint, purchases: selected, totals: totals,
                              pending: work.drafts, missing: missing, unfinishedCount: work.unknown,
                              isHistorical: cutoff != nil, priceCards: work.cards, priceCardDetails: work.details)
    }

    /// Keep IDs of immutable evidence instead of copying the entire ledger
    /// into each reply. Open prices and coverage cannot be recovered later
    /// from a revision number alone.
    private struct SavedAnswer: Codable {
        var checkpoint: SpendingCheckpoint
        let revisions: [Int64]
        let totals: [LedgerCurrency: Int64]
        let pendingIDs: [UUID]
        let missing: [String]
        let priceCards: [String]
        let unfinishedCount: Int

        init(_ report: SpendingReport) {
            checkpoint = report.checkpoint
            revisions = report.purchases.map(\.revision)
            totals = report.totals
            pendingIDs = report.pending.map(\.id)
            missing = report.missing
            priceCards = report.priceCards
            unfinishedCount = report.unfinishedCount
        }
    }

    private enum Answer: Codable {
        case saved(SavedAnswer)
        case comparison(SavedAnswer, SavedAnswer)
        case clarification
        case overflow
    }

    /// A saved answer must never silently change its total. Drop answers that
    /// used the erased data. An unrelated answer can point to the preceding
    /// surviving checkpoint without changing any of its operands.
    func removeRelatedAnswers(revisions: Set<Int64>, operations: Set<UUID>, names: Set<String>,
                              priceCardNames: Set<String>, erasedPurchases: [Purchase]) throws {
        let decoder = JSONDecoder()
        let questions = try database.rows("""
            SELECT id,query,answer FROM chat_messages WHERE state='question'
            """) { try ($0.id(0), $0.text(1), $0.optionalText(2)) }

        // Legacy answers retain only the item and an optional measurement
        // for unpriced rows. Another paid item can still own the same label.
        let cardNames = names.union(priceCardNames)
        func mentionsCard(_ label: String) -> Bool {
            if cardNames.contains(ItemName.identity(label)) { return true }
            let fields = label.split(separator: " ", maxSplits: 2)
            guard fields.count == 3, LedgerQuantity.parse(fields.prefix(2).joined(separator: " ")) != nil
            else { return false }
            return cardNames.contains(ItemName.identity(String(fields[2])))
        }
        func affected(_ value: SavedAnswer) -> Bool {
            !revisions.isDisjoint(with: value.revisions) || !operations.isDisjoint(with: value.pendingIDs)
                || value.priceCards.contains(where: mentionsCard)
                || value.missing.contains { names.contains(ItemName.identity($0)) }
        }
        // Overflow responses lack operand IDs. Only drop them when the
        // deleted payment (including a past edit) could have contributed.
        func overlaps(_ scope: SpendingQuery) -> Bool {
            let items = scope.namedItems.map { Set($0.map(ItemName.identity)) }
            return erasedPurchases.contains { item in
                scope.includes(day: item.paidDay) && items?.contains(ItemName.identity(item.item)) != false
            }
        }
        func adjusted(_ saved: SavedAnswer) throws -> SavedAnswer {
            var updated = saved
            let old = saved.checkpoint
            guard revisions.contains(old.revision) else { return saved }
            let previous = try database.rows("""
                SELECT seq, operation_id FROM revisions WHERE seq < ? ORDER BY seq DESC LIMIT 1
                """, [.integer(old.revision)]) { try ($0.integer(0), $0.id(1)) }.first
            updated.checkpoint = SpendingCheckpoint(storeToken: old.storeToken,
                                                  revision: previous?.0 ?? 0, operationID: previous?.1)
            return updated
        }

        for (id, question, body) in questions {
            let query = try decoder.decode(SpendingQuery.self, from: Data(question.utf8))
            let labels = (query.namedItems ?? []) + (query.against?.query.namedItems ?? [])
            var remove = labels.contains { names.contains(ItemName.identity($0)) }
            var replacement: Answer?
            if let body, !remove {
                switch try decoder.decode(Answer.self, from: Data(body.utf8)) {
                case .saved(let value):
                    remove = affected(value)
                    if !remove, revisions.contains(value.checkpoint.revision) {
                        replacement = .saved(try adjusted(value))
                    }
                case .comparison(let left, let right):
                    remove = affected(left) || affected(right)
                    if !remove, revisions.contains(left.checkpoint.revision) {
                        replacement = .comparison(try adjusted(left), try adjusted(right))
                    }
                case .overflow:
                    remove = overlaps(query) || query.against.map { overlaps($0.query) } == true
                case .clarification: break
                }
            }
            if remove {
                try database.execute("DELETE FROM chat_messages WHERE id=?", [.id(id)])
            } else if let replacement {
                try database.execute("UPDATE chat_messages SET answer=? WHERE id=?", [try Self.json(replacement), .id(id)])
                _ = try readAnswer(for: id)
            }
        }
    }

    func saveAnswer(to id: UUID, query: SpendingQuery) throws {
        let scope = query == .clarification ? query : try query.validated()
        let answer: Answer
        do {
            if scope.metric == .clarify {
                answer = .clarification
            } else {
                let result = try reports(scope, excluding: id)
                if let other = result.comparison {
                    answer = .comparison(SavedAnswer(result), SavedAnswer(other))
                } else {
                    answer = .saved(SavedAnswer(result))
                }
            }
        } catch SpendingError.overflow {
            answer = .overflow
        }
        try database.execute("""
            UPDATE chat_messages SET state='question',query=?,answer=? WHERE id=? AND state='received'
            """, [try Self.json(scope), try Self.json(answer), .id(id)])
    }

    /// Older builds stored only the question. Never present a new calculation
    /// as the answer that was shown in that chat.
    func answer(for messageID: UUID) throws -> SpendingReport? {
        try database.transaction(write: false) { try readAnswer(for: messageID) }
    }

    func readAnswer(for messageID: UUID) throws -> SpendingReport? {
        let rows = try database.rows("""
            SELECT query, coalesce(answer,'') FROM chat_messages WHERE id=? AND state='question'
            """, [.id(messageID)]) { try ($0.text(0), $0.text(1)) }
        guard let (question, body) = rows.first else { throw LedgerError.conflict }
        guard !body.isEmpty else { return nil }
        let decoder = JSONDecoder()
        let query = try decoder.decode(SpendingQuery.self, from: Data(question.utf8))
        let answer = try decoder.decode(Answer.self, from: Data(body.utf8))
        switch answer {
        case .overflow: throw SpendingError.overflow
        case .clarification:
            guard query == .clarification else { throw LedgerError.damaged }
            return nil
        case .saved(let saved):
            guard query.against == nil, query.metric != .compare, query.metric != .clarify else {
                throw LedgerError.damaged
            }
            return try restore(saved, for: query)
        case .comparison(let first, let second):
            guard query.metric == .compare, let other = query.against, first.checkpoint == second.checkpoint
            else { throw LedgerError.damaged }
            var result = try restore(first, for: query)
            result.reference = .report(try restore(second, for: other.query))
            return result
        }
    }

    private func restore(_ saved: SavedAnswer, for query: SpendingQuery) throws -> SpendingReport {
        let checkpoint = try checkedCheckpoint(saved.checkpoint)
        let purchases = try database.rows("""
            SELECT r.payment_id, l.line_id, r.seq, l.raw_label, r.total_minor,
                   r.code, r.scale, r.paid_day, l.quantity_decimal, l.unit, \(Self.receiptLabels)
            FROM json_each(?1) a JOIN revisions r ON r.seq = a.value
            JOIN lines l ON l.revision = r.seq
            JOIN receipts current ON current.operation_id = r.operation_id
            WHERE r.seq <= ?2 AND NOT EXISTS (
                SELECT 1 FROM revisions n WHERE n.replaces = r.seq AND n.seq <= ?2)
            ORDER BY a.key
            """, [try Self.json(saved.revisions), .integer(checkpoint.revision)], read: Self.purchase)
        let drafts = try database.rows("""
            SELECT r.draft, r.operation_id FROM json_each(?) a
            JOIN receipts r ON r.operation_id = a.value ORDER BY a.key
            """, [try Self.json(saved.pendingIDs)]) { try Self.decodeSource($0.text(0), id: $0.id(1)) }
        guard purchases.map(\.revision) == saved.revisions,
              Set(purchases.map(\.id)).count == purchases.count,
              drafts.map(\.id) == saved.pendingIDs, try purchases.subtotals() == saved.totals
        else { throw LedgerError.damaged }
        return SpendingReport(query: query, checkpoint: checkpoint, purchases: purchases, totals: saved.totals,
                              pending: drafts, missing: saved.missing, unfinishedCount: saved.unfinishedCount,
                              isHistorical: true, priceCards: saved.priceCards)
    }

    // A successor outside the selected dates or with a different label still
    // supersedes the old purchase. Categories are resolved after date filtering.
    // Match the price book even when a missing price was supplied later
    // or the original price was corrected during currency selection.
    private static let matchedPurchases = """
        SELECT r.payment_id, l.line_id, r.seq, l.raw_label, r.total_minor,
               r.code, r.scale, r.paid_day, l.quantity_decimal, l.unit, \(receiptLabels)
        FROM revisions r JOIN lines l ON l.revision = r.seq
        JOIN receipts current ON current.operation_id = r.operation_id
        JOIN receipts origin ON origin.operation_id = r.payment_id
        JOIN revisions initial ON initial.operation_id = r.payment_id
        LEFT JOIN receipts prior ON prior.operation_id = json_extract(origin.draft, '$.priorDraftID')
        LEFT JOIN chat_parts part ON part.operation_id = r.payment_id
        LEFT JOIN chat_messages m ON m.id = part.message_id
        WHERE r.seq <= ?1
          AND NOT EXISTS (SELECT 1 FROM revisions n WHERE n.replaces = r.seq AND n.seq <= ?1)
          AND (?2 IS NULL OR r.paid_day >= ?2)
          AND (?3 IS NULL OR r.paid_day < ?3)
          AND (?4 IS NULL OR l.item_key IN (SELECT value FROM json_each(?4)))
        ORDER BY r.paid_day DESC, coalesce(m.received_ms, prior.received_ms, origin.received_ms) DESC,
                 initial.seq DESC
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
        var details: [Int: String] = [:]
        var names: Set<String> = []
        var unknown = 0
    }

    /// Pending changes can affect both their proposed scope and the scope
    /// of the revision under review. Never count a draft as confirmed money.
    private func outstanding(in scope: SpendingQuery, excluding question: UUID?) throws -> Outstanding {
        let selected = scope.namedItems.map { Set($0.map(ItemName.identity)) }
        func matches(_ name: String, _ day: String, category: ExpenseCategory? = nil) -> Bool {
            guard scope.includes(day: day) else { return false }
            if let filter = scope.items.category { return (category ?? .suggested(for: name)) == filter }
            // An unpriced item may not have appeared in the paid labels
            // that populated the query. Surface it without adding money.
            if case .variants(let base, _) = scope.items { return GroceryRecall.contains(name, for: base) }
            return selected?.contains(ItemName.identity(name)) ?? true
        }
        var work = Outstanding()
        _ = try database.rows("""
            SELECT m.operation_id, coalesce(m.draft, ''), coalesce(l.raw_label, ''), coalesce(old.paid_day, ''),
                   json_extract(earlier.draft, '$.categoryOverride')
            FROM unfinished_receipts u JOIN receipts m USING (operation_id)
            LEFT JOIN revisions old ON old.seq = m.target
            LEFT JOIN lines l ON l.revision = old.seq
            LEFT JOIN receipts earlier ON earlier.operation_id = old.operation_id
            ORDER BY m.rowid
            """) { row in
            let body = try row.text(1)
            let oldLabel = try row.text(2)
            let oldDay = try row.text(3)
            let oldCategory = try row.optionalText(4).flatMap(ExpenseCategory.init(rawValue:))
            let oldMatches = !oldLabel.isEmpty && matches(oldLabel, oldDay, category: oldCategory)
            if body.isEmpty {
                if oldLabel.isEmpty || oldMatches { work.unknown += 1 }
                return
            }
            let draft = try Self.decodeSource(body, id: row.id(0))
            let newMatches = matches(draft.item, draft.paidDay, category: draft.categoryOverride)
            guard newMatches || oldMatches else { return }
            if newMatches { work.names.insert(ItemName.identity(draft.item)) }
            if oldMatches { work.names.insert(ItemName.identity(oldLabel)) }
            work.drafts.append(draft)
        }
        _ = try database.rows("""
            SELECT coalesce(d.item,p.item), coalesce(d.paid_day,json_extract(m.input,'$.day')),
                   CASE WHEN d.part_id IS NULL THEN json_extract(p.evidence,'$.quantity') ELSE d.quantity END,
                   CASE WHEN d.part_id IS NULL THEN json_extract(p.evidence,'$.variety') ELSE d.variety END,
                   CASE WHEN d.part_id IS NULL THEN json_extract(p.evidence,'$.shop') ELSE d.shop END
            FROM chat_parts p JOIN chat_messages m ON m.id=p.message_id
            LEFT JOIN pending_details d ON d.part_id=p.id
            WHERE p.operation_id IS NULL AND p.discarded=0 ORDER BY m.rowid,p.position
            """) { row in
            let name = try row.text(0)
            if try matches(name, row.text(1)) {
                let quantity = try row.optionalText(2)
                let labels = try [row.optionalText(3), row.optionalText(4)].compactMap { $0 }
                if !labels.isEmpty { work.details[work.cards.count] = labels.joined(separator: " · ") }
                work.cards.append(quantity.map { $0 + " " + name } ?? name)
                work.names.insert(ItemName.identity(name))
            }
        }
        let days = try database.rows("""
            SELECT json_extract(input,'$.day') FROM chat_messages
            WHERE state IN ('received','processing','review') AND id IS NOT ?
            """, [question.map(SQLValue.id) ?? .null]) { try $0.text(0) }
        for day in days where scope.includes(day: day) { work.unknown += 1 }
        return work
    }

    /// Start at the exact cited revision. Later changes must never replace
    /// its evidence, even if the same payment is renamed, moved or voided.
    func source(for purchase: Purchase) throws -> [PurchaseSource] {
        try database.transaction(write: false) { try readSource(for: purchase) }
    }

    private static let sourceRows = """
        SELECT r.payment_id, l.line_id, r.seq, l.raw_label, r.total_minor, r.code, r.scale,
               r.paid_day, l.quantity_decimal, l.unit, \(receiptLabels),
               current.draft, current.received_ms, current.time_zone,
               coalesce(prior.draft, ''),coalesce(json_extract(msg.input,'$.text'),''),coalesce(part.reply_text,''), current.operation_id
        FROM revisions r
        JOIN lines l ON l.revision = r.seq
        JOIN receipts current ON current.operation_id = r.operation_id
        LEFT JOIN chat_parts part ON part.operation_id = r.payment_id
        LEFT JOIN chat_messages msg ON msg.id = part.message_id
        LEFT JOIN discarded d ON d.operation_id = json_extract(current.draft, '$.priorDraftID')
        LEFT JOIN receipts prior ON prior.operation_id = d.operation_id
        """

    func readSource(for purchase: Purchase) throws -> [PurchaseSource] {
        let history = try database.rows("""
            WITH RECURSIVE chain(seq, replaces) AS (
                SELECT seq, replaces FROM revisions WHERE seq = ?1 AND payment_id = ?2
                UNION ALL
                SELECT p.seq, p.replaces FROM revisions p JOIN chain c ON p.seq = c.replaces
            )
            \(Self.sourceRows)
            WHERE r.seq IN (SELECT seq FROM chain)
            ORDER BY r.seq DESC
            """, [.integer(purchase.revision), .id(purchase.id)], read: Self.sourceRow)
        guard history.first?.purchase == purchase, history.last?.draft.id == purchase.id,
              history.allSatisfy({ $0.purchase.id == purchase.id && $0.purchase.lineID == purchase.lineID })
        else { throw SpendingError.unavailableSource }
        return history
    }

    /// Schema triggers check revision links on insert. Verify every line,
    /// including old edits and voided payments, without a recursive lookup
    /// per active payment or a second in-memory copy of the full history.
    func verifyArchiveSources() throws {
        _ = try database.rows(Self.sourceRows) { row -> Void in
            _ = try Self.sourceRow(row)
        }
    }

    private static func sourceRow(_ row: SQLRow) throws -> PurchaseSource {
        let revision = try Self.purchase(row)
        let draft = try Self.decodeSource(row.text(13), id: row.id(19))
        guard revision.item == draft.item, revision.paidDay == draft.paidDay, revision.quantity == draft.quantity,
              revision.shop == draft.shop, revision.variety == draft.variety,
              try draft.historicalMinorUnits(in: revision.currency) == revision.amountMinor
        else { throw SpendingError.unavailableSource }
        let prior = try draft.priorDraftID.map { id in
            let earlier = try Self.decodeSource(row.text(16), id: id)
            guard draft.id == revision.id, earlier.priorDraftID == nil,
                  draft.item == earlier.item, draft.paidDay == earlier.paidDay, draft.quantity == earlier.quantity,
                  draft.format == earlier.format, draft.amount != earlier.amount,
                  draft.categoryOverride == earlier.categoryOverride, draft.shop == earlier.shop,
                  draft.variety == earlier.variety
            else { throw SpendingError.unavailableSource }
            return earlier
        }
        let original = try row.text(17)
        let reply = try row.text(18)
        return try PurchaseSource(purchase: revision, draft: draft, priorDraft: prior,
                                  receivedMS: row.integer(14), timeZone: row.text(15),
                                  originalText: original.isEmpty ? nil : original,
                                  replyText: reply.isEmpty ? nil : reply)
    }

    private static func decodeSource(_ json: String, id: UUID) throws -> PurchaseDraft {
        guard let value = try? JSONDecoder().decode(PurchaseDraft.self, from: Data(json.utf8)),
              value.id == id else { throw LedgerError.damaged }
        return value
    }
}
#endif
