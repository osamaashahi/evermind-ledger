#if canImport(SQLite3)
import Foundation

enum JournalFileError: LocalizedError {
    case notEmpty, invalid, tooLarge, checkpoint, mergeChanged
    case fileFormat, keyFormat, keyOrFile, archiveContents

    var errorDescription: String? {
        switch self {
        case .mergeChanged: return "The journal or backup changed. Refresh the merge preview before continuing."
        case .notEmpty: return "Restore requires an empty journal. Your current journal is unchanged."
        case .fileFormat: return "This file is incomplete or isn’t a Sumrise backup. Download the original .sumrise file in Files and select it again."
        case .keyFormat: return "Paste the entire recovery key. A Sumrise key has 44 characters including the final = sign."
        case .keyOrFile: return "This key couldn’t open this file. Check the key saved with this exact export. If they match, try another copy of the original file."
        case .archiveContents: return "The key worked, but the journal inside the backup failed its safety checks. Keep this file and key. No entries were changed."
        case .invalid: return "The backup contents couldn’t be verified. Keep the original file. Your journal is unchanged."
        case .tooLarge: return "This version supports backups up to 32 MB."
        case .checkpoint: return "Journal entries were removed, but storage cleanup is incomplete. Close and reopen Sumrise before continuing."
        }
    }
}

/// No database files or SQL cross the import boundary. Table names, column
/// order, triggers and constraints always come from the local application.
struct JournalArchive: Codable, Sendable {
    static let maximumSize = 32 * 1024 * 1024
    static let schema: Int64 = 9
    static let legacyTables = ["ledger_identity", "currency", "default_currency", "chats",
                         "chat_selection", "receipts", "discarded", "chat_messages",
                         "chat_parts", "revisions", "lines", "confirmed_labels"]
    static let tables = legacyTables + ["pending_details"]

    let version: Int64
    let rows: [String: [[SQLValue]]]
}

struct BackupSummary: Equatable, Sendable {
    let expenses: Int
    let pending: Int
}

enum RestoreEligibility: Equatable, Sendable {
    case empty, currencyOnly, history
}

extension LedgerStore {
    /// pragma_table_info omits the generated chat ID. Preserve insertion
    /// order for replies, pending drafts and payments recorded the same day.
    func columns(_ table: String) throws -> [String] {
        try database.strings("SELECT name FROM pragma_table_info('\(table)') ORDER BY cid")
    }

    func archive() throws -> Data {
        try database.transaction(write: false) { try archiveInTransaction() }
    }

    // Stable encoding lets a merge detect changes even to pending details,
    // which do not advance the purchase revision number.
    func archiveInTransaction() throws -> Data {
        guard database.inTransaction else { throw LedgerError.unavailable }
        let version = try LedgerSchema.validate(database, latest: JournalArchive.schema)
        var rows = [String: [[SQLValue]]]()
        for table in JournalArchive.tables {
            let names = try columns(table).joined(separator: ",")
            rows[table] = try database.rows("SELECT \(names) FROM \(table) ORDER BY rowid") {
                try $0.archiveValues()
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let result = try encoder.encode(JournalArchive(version: version, rows: rows))
        guard result.count <= JournalArchive.maximumSize else { throw JournalFileError.tooLarge }
        return result
    }

    // Use the same test for the UI hint and the final transactional guard.
    // A journal can look empty while keeping a currency or older receipts.
    func restoreEligibility() throws -> RestoreEligibility {
        let state = try database.integer("""
            SELECT CASE WHEN EXISTS(SELECT 1 FROM receipts)
                OR EXISTS(SELECT 1 FROM chat_messages) OR EXISTS(SELECT 1 FROM confirmed_labels)
                OR EXISTS(SELECT 1 FROM chats WHERE title IS NOT NULL OR id != '\(LedgerChat.originalID.uuidString)')
                THEN 2 WHEN EXISTS(SELECT 1 FROM currency) THEN 1 ELSE 0 END
            """)
        switch state {
        case 0: return .empty
        case 1: return .currencyOnly
        default: return .history
        }
    }

    /// Only the explicitly named local guards are suspended and only inside
    /// the write transaction. A throw also rolls back the DDL.
    func suspending(_ guards: [String], perform: () throws -> Void) throws {
        guard database.inTransaction else { throw LedgerError.unavailable }
        var definitions = [String]()
        for name in guards {
            guard let sql = try database.strings("SELECT sql FROM sqlite_schema WHERE type='trigger' AND name='\(name)'").first
            else { throw LedgerError.damaged }
            definitions.append(sql)
            try database.script("DROP TRIGGER \(name)")
        }
        try perform()
        for sql in definitions { try database.script(sql) }
    }

    func restoreArchive(_ data: Data) throws -> LedgerSnapshot {
        guard data.count <= JournalArchive.maximumSize else { throw JournalFileError.tooLarge }
        guard let file = try? JSONDecoder().decode(JournalArchive.self, from: data),
              (6...JournalArchive.schema).contains(file.version),
              Set(file.rows.keys) == Set(file.version < 8 ? JournalArchive.legacyTables : JournalArchive.tables)
        else { throw JournalFileError.invalid }
        return try database.transaction {
            guard try restoreEligibility() == .empty else { throw JournalFileError.notEmpty }
            try database.script("PRAGMA defer_foreign_keys = ON")
            // Historical purchases can have a different currency than today's
            // default. Questions and their original answers are restored together.
            try suspending(["keep_identity", "capture_first", "validate_currency"]) {
                try database.script("DELETE FROM ledger_identity; DELETE FROM chat_selection; DELETE FROM chats;")
                for table in JournalArchive.tables {
                    // v8 pending corrections predate shop and variety. Restore
                    // the original four values with both newer labels absent.
                    let names = table == "pending_details" && file.version == 8
                        ? ["part_id", "item", "quantity", "paid_day"] : try columns(table)
                    let placeholders = names.map { _ in "?" }.joined(separator: ",")
                    let insert = "INSERT INTO \(table)(\(names.joined(separator: ","))) VALUES(\(placeholders))"
                    for values in file.rows[table] ?? [] {
                        guard values.count == names.count else { throw JournalFileError.invalid }
                        try database.execute(insert, values)
                    }
                }
            }
            try recoverAttempts()
            _ = try LedgerSchema.validate(database, latest: JournalArchive.schema)
            let result = try readSnapshot()
            guard Set(result.purchases.map(\.id)).count == result.purchases.count,
                  Set(result.messages.map(\.id)).count == result.messages.count,
                  Set(result.chats.map(\.id)).count == result.chats.count,
                  result.chats.contains(where: { $0.id == LedgerChat.originalID }),
                  try database.integer("""
                    SELECT count(*) FROM chat_parts p JOIN chat_messages m ON m.id=p.message_id
                    JOIN chat_messages n ON n.id=p.number_message WHERE m.chat_id != n.chat_id
                    """) == 0 else { throw JournalFileError.invalid }
            try validateRestoredRows(result)
            try verifyArchiveSources()
            for message in result.messages where message.state == .question {
                do { _ = try readAnswer(for: message.id) }
                catch SpendingError.overflow { continue } // valid saved overflow response
            }
            return result
        }
    }

    /// Verify the invariants skipped by historical bulk insertion, including
    /// voids (which have no line). A manual purchase may legitimately predate
    /// today's default currency. Only an actual original binding constrains it.
    func validateRestoredRows(_ snapshot: LedgerSnapshot) throws {
        guard try database.integer("""
            SELECT count(*) FROM revisions child JOIN revisions parent ON parent.seq=child.replaces
            WHERE child.code != parent.code OR child.scale != parent.scale
            """) == 0,
              try database.integer("""
            SELECT count(*) FROM revisions r JOIN chat_parts p ON p.operation_id=r.operation_id
            JOIN chat_messages m ON m.id=p.message_id
            WHERE r.replaces IS NULL AND p.discarded=0 AND m.bound_code IS NOT NULL AND m.bound_code != r.code
            """) == 0 else { throw JournalFileError.invalid }

        for draft in snapshot.pending { try draft.validateStoredDraft() }
        for message in snapshot.messages {
            guard PurchaseDay.date(message.input.day, zone: .gmt) != nil else { throw JournalFileError.invalid }
            for part in message.parts {
                // Corrections can hide the original labels. Check both forms.
                try PurchaseDraft.validateLabels(shop: part.evidence?.shop, variety: part.evidence?.variety)
                try PurchaseDraft.validateLabels(shop: part.shop, variety: part.variety)
            }
        }
        for chat in snapshot.chats {
            if let title = chat.customTitle {
                guard title == LedgerChat.title(title),
                      !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
                else { throw JournalFileError.invalid }
            }
        }
        // The projected snapshot can show a corrected name in place of the
        // original one. Validate the underlying stored names independently.
        _ = try database.rows("SELECT item FROM chat_parts UNION ALL SELECT item_key FROM confirmed_labels") { row -> Void in
            try PurchaseDraft.validateItem(row.text(0), quantity: nil)
        }
        _ = try database.rows("SELECT raw_label,item_key FROM lines") { row -> Void in
            guard try ItemName.key(row.text(0)).utf8.elementsEqual(row.text(1).utf8)
            else { throw JournalFileError.invalid }
        }
    }

    /// Clear all journal tables as one unit. Rotate the identity so an old
    /// checkpoint cannot address newly created purchases after a reset.
    func eraseJournal() throws -> (snapshot: LedgerSnapshot, cleaned: Bool) {
        let empty = try database.transaction {
            try database.script("PRAGMA defer_foreign_keys = ON")
            try suspending(["keep_receipt", "keep_revision", "keep_line", "keep_discard",
                            "keep_identity", "keep_scale", "keep_default", "keep_message", "keep_part"]) {
                for name in JournalArchive.tables.reversed() { try database.script("DELETE FROM \(name)") }
                try database.script("""
                    INSERT INTO ledger_identity VALUES(1, lower(hex(randomblob(16))));
                    INSERT INTO chats(id) VALUES('\(LedgerChat.originalID.uuidString)');
                    INSERT INTO chat_selection VALUES(1,'\(LedgerChat.originalID.uuidString)');
                    """)
            }
            _ = try LedgerSchema.validate(database, latest: JournalArchive.schema)
            return try readSnapshot()
        }
        // secure_delete is enabled at open. Clear WAL history too. Surface a
        // busy reader without leaving the old snapshot on screen after commit.
        return (empty, truncateHistory())
    }

    func erasePurchase(_ purchase: Purchase) throws -> (snapshot: LedgerSnapshot, cleaned: Bool) {
        try eraseEntries([purchase])
    }

    func eraseEntries(_ purchases: [Purchase], pending: [ChatPart] = []) throws -> (snapshot: LedgerSnapshot, cleaned: Bool) {
        guard !purchases.isEmpty || !pending.isEmpty else { throw LedgerError.conflict }
        return try eraseRecords(purchases: purchases, pending: pending)
    }

    func eraseDraft(_ draft: PurchaseDraft) throws -> (snapshot: LedgerSnapshot, cleaned: Bool) {
        try eraseRecords(draft: draft)
    }

    func eraseReview(_ message: ChatMessage) throws -> (snapshot: LedgerSnapshot, cleaned: Bool) {
        try eraseRecords(review: message)
    }

    /// Check every selected row before erasing any of them. A stale edit or
    /// price completion cancels the entire deletion, including mixed saves.
    private func eraseRecords(purchases: [Purchase] = [], pending: [ChatPart] = [],
                              draft: PurchaseDraft? = nil, review: ChatMessage? = nil)
        throws -> (snapshot: LedgerSnapshot, cleaned: Bool) {
        let snapshot = try database.transaction {
            let before = try readSnapshot()
            let paymentIDs = Set(purchases.map(\.id))
            let cardIDs = Set(pending.map(\.id))
            guard paymentIDs.count == purchases.count, cardIDs.count == pending.count,
                  purchases.allSatisfy(before.purchases.contains),
                  pending.allSatisfy(before.waitingForPrice.contains)
            else { throw LedgerError.conflict }
            if let draft {
                guard before.pending.contains(draft), draft.priorDraftID == nil else { throw LedgerError.conflict }
            }
            if let review {
                // A background suggestion can finish while the dialog is up.
                // Only the original unposted input is eligible for deletion.
                guard review.unfinished, before.messages.contains(where: {
                    $0.input == review.input && $0.unfinished && $0.parts.isEmpty
                }) else { throw LedgerError.conflict }
            }

            // Older journals may have a restored purchase with intervening
            // voids. Collect their receipts and checkpoints as well as edits.
            let payments = try Self.json(paymentIDs)
            let chain = try database.rows("""
                SELECT seq, operation_id FROM revisions WHERE payment_id IN (SELECT value FROM json_each(?))
                """, [payments]) { try ($0.integer(0), $0.id(1)) }
            let revisions = Set(chain.map { $0.0 })
            var operations = Set(chain.map { $0.1 })
            var names = Set(pending.map { ItemName.key($0.item) })
            var priceCardNames = Set<String>()
            var erasedPurchases = [Purchase]()
            for purchase in purchases {
                for source in try readSource(for: purchase) {
                    erasedPurchases.append(source.purchase)
                    names.insert(ItemName.key(source.purchase.item))
                    if let prior = source.priorDraft { operations.insert(prior.id) }
                }
            }
            if let draft {
                operations.insert(draft.id)
                names.insert(ItemName.key(draft.item))
            }

            try database.script("PRAGMA defer_foreign_keys = ON")
            try suspending(["keep_receipt", "keep_revision", "keep_line", "keep_discard", "keep_message",
                            "keep_part", "protect_message", "seal_answer"]) {
                if let review {
                    try database.execute("DELETE FROM chat_messages WHERE id=?", [.id(review.id)])
                }
                let remainingDrafts = Set(before.pending.map(\.id)).subtracting(operations)
                for message in before.messages {
                    var selected = message.parts.filter { part in
                        cardIDs.contains(part.id) || part.operationID.map(operations.contains) == true
                    }
                    guard !selected.isEmpty else { continue }
                    // An old soft-discarded card cannot keep a message with no
                    // surviving purchases alive after its last live sibling goes.
                    let discarded = message.parts.filter(\.discarded)
                    if selected.count + discarded.count == message.parts.count {
                        selected += discarded
                        operations.formUnion(discarded.compactMap(\.operationID))
                    }

                    // The projected name may have changed. A manual unpriced
                    // card has no parsed evidence, so read its original label too.
                    let originals = try database.rows("""
                        SELECT id,item FROM chat_parts WHERE id IN (SELECT value FROM json_each(?))
                        """, [try Self.json(selected.map(\.id))]) { try ($0.id(0), $0.text(1)) }
                    let originalNames = Dictionary(originals, uniquingKeysWith: { first, _ in first })
                    guard originalNames.count == selected.count else { throw LedgerError.damaged }
                    for part in selected {
                        let labels = [part.item, part.evidence?.item, originalNames[part.id]].compactMap { $0 }
                        names.formUnion(labels.map(ItemName.key))
                        if part.operationID == nil || part.replyText != nil {
                            priceCardNames.formUnion(labels.map(ItemName.identity))
                        }
                    }
                    try eraseParts(selected, of: message, remainingDrafts: remainingDrafts)
                }
                try database.execute("""
                    DELETE FROM lines WHERE revision IN (SELECT value FROM json_each(?))
                    """, [try Self.json(revisions)])
                try database.execute("""
                    DELETE FROM revisions WHERE payment_id IN (SELECT value FROM json_each(?))
                    """, [payments])
                let receipts = try Self.json(operations)
                try database.execute("DELETE FROM discarded WHERE operation_id IN (SELECT value FROM json_each(?))", [receipts])
                try database.execute("DELETE FROM receipts WHERE operation_id IN (SELECT value FROM json_each(?))", [receipts])

                // Preserve labels and unrelated answers owned by other entries.
                let retained = Set(try database.strings("SELECT DISTINCT item_key FROM lines"))
                    .union(try database.strings("SELECT DISTINCT item FROM chat_parts").map(ItemName.key))
                    .union(try database.strings("SELECT DISTINCT item FROM pending_details").map(ItemName.key))
                    .union(before.pending.filter { remainingDrafts.contains($0.id) }.map { ItemName.key($0.item) })
                let forgotten = names.subtracting(retained)
                for name in forgotten {
                    try database.execute("DELETE FROM confirmed_labels WHERE item_key=?", [.text(name)])
                }
                let forgottenIDs = Set(forgotten.map(ItemName.identity)).subtracting(retained.map(ItemName.identity))
                try removeRelatedAnswers(revisions: revisions, operations: operations, names: forgottenIDs,
                                         priceCardNames: priceCardNames, erasedPurchases: erasedPurchases)
            }
            _ = try LedgerSchema.validate(database, latest: JournalArchive.schema)
            return try readSnapshot()
        }
        return (snapshot, truncateHistory())
    }

    /// A shared message's raw text cannot safely be split. Keep independent
    /// siblings, including their evidence, reply links and any currency hint.
    private func eraseParts(_ selected: [ChatPart], of message: ChatMessage, remainingDrafts: Set<UUID>) throws {
        let parts = try Self.json(selected.map(\.id))
        try database.execute("""
            DELETE FROM chat_messages WHERE state='linked' AND id IN (
                SELECT number_message FROM chat_parts WHERE id IN (SELECT value FROM json_each(?)))
            """, [parts])
        try database.execute("DELETE FROM chat_parts WHERE id IN (SELECT value FROM json_each(?))", [parts])
        if selected.count == message.parts.count {
            try database.execute("DELETE FROM chat_messages WHERE id=?", [.id(message.id)])
        } else {
            let hasUnboundDraft = message.currency == nil && message.parts.contains { part in
                part.operationID.map(remainingDrafts.contains) == true || (part.needsPrice && !selected.contains(part))
            }
            let redacted = message.input.redacted(preserveCurrencyHint: hasUnboundDraft)
            try database.execute("""
                UPDATE chat_messages SET input=?, v13_prediction=NULL, suggestion_attempt=NULL WHERE id=?
                """, [try Self.json(redacted), .id(message.id)])
        }
    }

    private func truncateHistory() -> Bool {
        // A successful WAL truncation reports no busy reader and no pages
        // remaining in either count. A missing WAL reports negative counts.
        let result = try? database.rows("PRAGMA wal_checkpoint(TRUNCATE)") { row in
            try row.integer(0) == 0 && row.integer(1) == 0 && row.integer(2) == 0
        }
        return result == [true]
    }
}
#endif
