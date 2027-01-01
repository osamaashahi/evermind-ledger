#if canImport(SQLite3)
import Foundation

/// The two archives bind the user's approval to the exact file and local
/// journal they reviewed. These values are held only while the sheet is open.
struct MergePreview: Sendable {
    let expenses: Int
    let pending: Int
    let duplicates: Int
    let conflicts: Int
    fileprivate let source: Data
    fileprivate let destination: Data
    fileprivate let rows: [String: [[SQLValue]]]
}

// SQLite text keys can differ by case even when they decode as the same UUID.
// Treat a collision as an invalid file rather than trapping in Dictionary.
private func mergeIndex<Key: Hashable, Value>(_ rows: [(Key, Value)]) throws -> [Key: Value] {
    try Dictionary(rows, uniquingKeysWith: { _, _ in throw JournalFileError.invalid })
}

private struct Destination: Sendable {
    let archive: Data
    let snapshot: LedgerSnapshot
    let receipts: Set<UUID>
    let scales: [String: Int64]
    let lastRevision: Int64
    let occupiedPositions: Set<String>
}

private struct Additions {
    var payments = Set<UUID>()
    var drafts = Set<UUID>()
    var messages = Set<UUID>()
    var parts = Set<UUID>()
    var pending = 0
    var duplicates = 0
    var conflicts = 0
}

extension LedgerStore {
    func previewMerge(_ data: Data) async throws -> MergePreview {
        // Even callers outside the Files screen must pass full archive validation.
        let scratch = try LedgerStore()
        let incoming = try await scratch.restoreArchive(data)
        let local = try database.transaction(write: false) {
            try Destination(
                archive: archiveInTransaction(), snapshot: readSnapshot(),
                receipts: Set(database.rows("SELECT operation_id FROM receipts") { try $0.id(0) }),
                scales: mergeIndex(database.rows("SELECT code,scale FROM currency") {
                    try ($0.text(0), $0.integer(1))
                }),
                lastRevision: database.integer("SELECT coalesce(max(seq),0) FROM revisions"),
                occupiedPositions: Set(database.strings("SELECT message_id || ':' || position FROM chat_parts"))
            )
        }
        return try await scratch.planMerge(data, incoming: incoming, into: local)
    }

    /// Runs on the isolated copy. Only live purchases and actionable pending
    /// entries can bring their associated evidence across. A saved answer is
    /// specific to its own journal's revision numbers.
    private func planMerge(_ data: Data, incoming: LedgerSnapshot, into local: Destination) throws -> MergePreview {
        var add = Additions()
        let current = local.snapshot
        let messages = try mergeIndex(current.messages.map { ($0.id, $0) })
        let parts = Set(current.messages.flatMap(\.parts).map(\.id))
        let purchases = try mergeIndex(current.purchases.map { ($0.id, $0) })
        let drafts = try mergeIndex(current.pending.map { ($0.id, $0) })
        let oldParts = try mergeIndex(incoming.messages.flatMap(\.parts).compactMap { part in
            part.operationID.map { ($0, part) }
        })
        let positions = try mergeIndex(database.rows("""
            SELECT id,message_id || ':' || position FROM chat_parts
            """) { try ($0.id(0), $0.text(1)) })
        let prior = try mergeIndex(database.rows("""
            SELECT operation_id,json_extract(draft,'$.priorDraftID') FROM receipts
            WHERE kind='add' AND json_extract(draft,'$.priorDraftID') IS NOT NULL
            """) { try ($0.id(0), $0.id(1)) })
        let blocked = try Set(database.rows("SELECT payment_id,operation_id FROM revisions") { row -> UUID? in
            try local.receipts.contains(row.id(1)) ? row.id(0) : nil
        }.compactMap { $0 })
        let parents = try mergeIndex(incoming.messages.map { ($0.id, $0) })

        func compatible(_ currency: LedgerCurrency?) -> Bool {
            guard let currency else { return current.currency == nil }
            guard current.currency != nil else { return false }
            return local.scales[currency.code].map { $0 == Int64(currency.scale) } ?? true
        }
        func accepts(_ part: ChatPart) -> Bool {
            guard !parts.contains(part.id), let position = positions[part.id],
                  !local.occupiedPositions.contains(position),
                  let parent = parents[part.messageID], parent.state == .posted,
                  compatible(parent.currency) else { return false }
            guard let existing = messages[part.messageID] else { return true }
            // A partial deletion can leave a redacted parent and a gap. Keep
            // the local text and never reattach a part to a changed capture.
            return existing.state == .posted && existing.currency == parent.currency &&
                existing.receivedMS == parent.receivedMS &&
                (existing.input == parent.input || existing.input == parent.input.redacted(preserveCurrencyHint: false)
                    || existing.input == parent.input.redacted(preserveCurrencyHint: true))
        }
        for item in incoming.purchases {
            if let existing = purchases[item.id] {
                if existing.lineID == item.lineID && existing.item == item.item &&
                    existing.amountMinor == item.amountMinor && existing.paidDay == item.paidDay &&
                    existing.currency == item.currency && existing.quantity == item.quantity &&
                    existing.shop == item.shop && existing.variety == item.variety &&
                    existing.categoryOverride == item.categoryOverride {
                    add.duplicates += 1
                } else { add.conflicts += 1 }
                continue
            }
            guard !blocked.contains(item.id), prior[item.id].map(local.receipts.contains) != true,
                  compatible(item.currency), oldParts[item.id].map(accepts) != false else {
                add.conflicts += 1
                continue
            }
            add.payments.insert(item.id)
            if let part = oldParts[item.id] { add.parts.insert(part.id) }
        }
        // First-currency confirmation prices the whole queue together. Do
        // not combine unresolved queues with different currency hints.
        let canCombineDrafts = current.pending.isEmpty ||
            current.messages.currencyHint(for: current.pending) == incoming.messages.currencyHint(for: incoming.pending)
        for draft in incoming.pending {
            if let existing = drafts[draft.id] {
                if existing == draft { add.duplicates += 1 } else { add.conflicts += 1 }
                continue
            }
            guard canCombineDrafts, !local.receipts.contains(draft.id), incoming.currency == current.currency,
                  draft.priorDraftID == nil, oldParts[draft.id].map(accepts) != false else {
                add.conflicts += 1
                continue
            }
            add.drafts.insert(draft.id)
            if let part = oldParts[draft.id] { add.parts.insert(part.id) }
            add.pending += 1
        }
        let waiting = try mergeIndex(current.waitingForPrice.map { ($0.id, $0) })
        for part in incoming.waitingForPrice {
            if let existing = waiting[part.id] {
                if existing == part { add.duplicates += 1 } else { add.conflicts += 1 }
                continue
            }
            guard accepts(part) else { add.conflicts += 1; continue }
            add.parts.insert(part.id)
            add.pending += 1
        }
        for message in incoming.messages where message.unfinished {
            if let existing = messages[message.id] {
                if existing == message { add.duplicates += 1 } else { add.conflicts += 1 }
                continue
            }
            guard compatible(message.currency), message.parts.isEmpty else { add.conflicts += 1; continue }
            add.messages.insert(message.id)
            add.pending += 1
        }
        for part in incoming.messages.flatMap(\.parts) where add.parts.contains(part.id) {
            if messages[part.messageID] == nil { add.messages.insert(part.messageID) }
        }
        let partIDs = try Self.json(add.parts)
        let replies = try database.rows("""
            SELECT number_message FROM chat_parts WHERE number_message IS NOT NULL
              AND id IN (SELECT value FROM json_each(?))
            """, [partIDs]) { try $0.id(0) }
        for reply in replies {
            guard messages[reply] == nil, parents[reply]?.state == .linked else { throw JournalFileError.invalid }
            add.messages.insert(reply)
        }
        let selectedMessages = incoming.messages.filter { add.messages.contains($0.id) }
        let chats = Set(selectedMessages.map(\.input.chatID)).subtracting(current.chats.map(\.id))
        let currencies = Set(incoming.purchases.filter { add.payments.contains($0.id) }.map(\.currency.code))
            .union(selectedMessages.compactMap { $0.currency?.code }).subtracting(local.scales.keys)

        // Select only from the validated, normalized schema. No SQL or
        // identifiers from the file are ever evaluated by the destination.
        var rows = [String: [[SQLValue]]]()
        func select(_ table: String, _ key: String, _ values: SQLValue) throws {
            let names = try columns(table).joined(separator: ",")
            rows[table] = try database.rows("""
                SELECT \(names) FROM \(table) WHERE \(key) IN (SELECT value FROM json_each(?)) ORDER BY rowid
                """, [values]) { try $0.archiveValues() }
        }
        try select("currency", "code", Self.json(currencies))
        try select("chats", "id", Self.json(chats))
        try select("chat_messages", "id", Self.json(add.messages))
        try select("chat_parts", "id", partIDs)
        try select("pending_details", "part_id", partIDs)
        let paymentIDs = try Self.json(add.payments)
        let chain = try database.rows("""
            SELECT seq,operation_id FROM revisions WHERE payment_id IN (SELECT value FROM json_each(?)) ORDER BY seq
            """, [paymentIDs]) { try ($0.integer(0), $0.id(1)) }
        let originals = Set(add.payments.compactMap { prior[$0] })
        let receipts = Set(chain.map { $0.1 }).union(originals).union(add.drafts)
        try select("receipts", "operation_id", Self.json(receipts))
        try select("discarded", "operation_id", Self.json(originals))
        try select("revisions", "payment_id", paymentIDs)
        try select("lines", "revision", Self.json(chain.map { $0.0 }))

        // Payment, operation and line IDs are durable. Sequence numbers
        // belong to one database and must be translated as a complete chain.
        guard Int64(chain.count) < Int64.max - local.lastRevision else { throw JournalFileError.tooLarge }
        var mapping = [Int64: Int64]()
        for (offset, record) in chain.enumerated() {
            mapping[record.0] = local.lastRevision + Int64(offset) + 1
        }
        for (table, keys) in [("receipts", ["target"]), ("revisions", ["seq","replaces"]), ("lines", ["revision"])] {
            let names = try columns(table)
            let indices = names.indices.filter { keys.contains(names[$0]) }
            rows[table] = try rows[table]?.map { row in
                var result = row
                for index in indices {
                    if case .integer(let old) = row[index] {
                        guard let new = mapping[old] else { throw JournalFileError.invalid }
                        result[index] = .integer(new)
                    }
                }
                return result
            }
        }
        return MergePreview(expenses: add.payments.count, pending: add.pending,
                            duplicates: add.duplicates, conflicts: add.conflicts,
                            source: data, destination: local.archive, rows: rows)
    }

    func mergeBackup(_ data: Data, expected preview: MergePreview) throws -> LedgerSnapshot {
        try database.transaction {
            guard data == preview.source, try archiveInTransaction() == preview.destination else {
                throw JournalFileError.mergeChanged
            }
            let before = try readSnapshot()
            guard preview.expenses + preview.pending > 0 else { return before }
            try database.script("PRAGMA defer_foreign_keys = ON")
            // Historical payments can use a different currency from today's
            // default. Keep every immutability and revision guard in place.
            try suspending(["validate_currency"]) {
                for table in JournalArchive.tables {
                    guard let additions = preview.rows[table], !additions.isEmpty else { continue }
                    let names = try columns(table)
                    let values = names.map { _ in "?" }.joined(separator: ",")
                    let sql = "INSERT INTO \(table)(\(names.joined(separator: ","))) VALUES(\(values))"
                    for row in additions { try database.execute(sql, row) }
                }
            }
            let after = try readSnapshot()
            guard after.purchases.count == before.purchases.count + preview.expenses,
                  after.pendingCount == before.pendingCount + preview.pending,
                  after.currency == before.currency, after.activeChatID == before.activeChatID
            else { throw JournalFileError.invalid }
            try validateRestoredRows(after)
            try verifyArchiveSources()
            // Validate constraints and ensure the merged journal can still
            // be backed up before committing any additions.
            _ = try archiveInTransaction()
            return after
        }
    }
}
#endif
