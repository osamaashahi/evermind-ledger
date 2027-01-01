#if canImport(SQLite3)
import Foundation

enum JournalFileError: LocalizedError {
    case notEmpty, invalid, tooLarge, checkpoint

    var errorDescription: String? {
        switch self {
        case .notEmpty: return "Restore requires an empty journal. Your current journal is unchanged."
        case .invalid: return "Check the backup file and recovery key. Use the key created with this file."
        case .tooLarge: return "This version supports backups up to 32 MB."
        case .checkpoint: return "Journal entries were removed, but storage cleanup is incomplete. Close and reopen Sumrise before continuing."
        }
    }
}

/// No database files or SQL cross the import boundary. Table names, column
/// order, triggers and constraints always come from the local application.
struct JournalArchive: Codable, Sendable {
    static let maximumSize = 32 * 1024 * 1024
    static let schema: Int64 = 8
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
    private func columns(_ table: String) throws -> [String] {
        try database.strings("SELECT name FROM pragma_table_info('\(table)') ORDER BY cid")
    }

    func archive() throws -> Data {
        try database.transaction(write: false) {
            let version = try LedgerSchema.validate(database, latest: JournalArchive.schema)
            var rows = [String: [[SQLValue]]]()
            for table in JournalArchive.tables {
                let names = try columns(table).joined(separator: ",")
                rows[table] = try database.rows("SELECT \(names) FROM \(table) ORDER BY rowid") {
                    try $0.archiveValues()
                }
            }
            let result = try JSONEncoder().encode(JournalArchive(version: version, rows: rows))
            guard result.count <= JournalArchive.maximumSize else { throw JournalFileError.tooLarge }
            return result
        }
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
    private func suspending(_ guards: [String], perform: () throws -> Void) throws {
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
                    let names = try columns(table)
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
            try verifyArchiveSources()
            for message in result.messages where message.state == .question {
                do { _ = try readAnswer(for: message.id) }
                catch SpendingError.overflow { continue } // valid saved overflow response
            }
            return result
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
            for purchase in purchases {
                for source in try readSource(for: purchase) {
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
                    let selected = message.parts.filter { part in
                        cardIDs.contains(part.id) || part.operationID.map(operations.contains) == true
                    }
                    guard !selected.isEmpty else { continue }
                    names.formUnion(selected.map { ItemName.key($0.item) })
                    names.formUnion(selected.compactMap { $0.evidence.map { ItemName.key($0.item) } })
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
                try removeRelatedAnswers(revisions: revisions, operations: operations, names: forgotten)
            }
            try recoverAttempts()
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
        let result = try? database.rows("PRAGMA wal_checkpoint(TRUNCATE)") { try $0.integer(0) }
        return result == [0]
    }
}
#endif
