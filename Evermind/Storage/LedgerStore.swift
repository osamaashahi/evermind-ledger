#if canImport(SQLite3)
import Foundation

/// Owns the only live connection. No operation suspends while SQLite holds a transaction.
actor LedgerStore {
    let database: SQLiteDatabase

    static func open() throws -> LedgerStore {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { throw LedgerError.unavailable }
        var folder = support.appendingPathComponent("EvermindLedger", isDirectory: true)
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["EVERMIND_UI_TEST_ID"] {
            guard let run = UUID(uuidString: value) else { throw LedgerError.unsupported }
            folder = support.appendingPathComponent("EvermindUITests", isDirectory: true)
                .appendingPathComponent(run.uuidString, isDirectory: true)
        }
        #endif
        try SQLiteDatabase.prepareDirectory(folder)
        return try LedgerStore(url: folder.appendingPathComponent("payments.sqlite"))
    }

    init(url: URL) throws {
        database = try SQLiteDatabase.open(at: url)
    }

    func close() { database.close() }

    func snapshot() throws -> LedgerSnapshot {
        try database.transaction(write: false) { try readSnapshot() }
    }

    func submit(_ draft: PurchaseDraft) throws -> LedgerSnapshot {
        // Only confirmCurrency may link a repair to the input it closes.
        guard draft.priorDraftID == nil else { throw LedgerError.conflict }
        try draft.validate()
        // Durable receipt first. After interruption the same ID can be submitted
        // again or recovered through the outstanding drafts in confirmCurrency.
        try database.transaction {
            if try !isReplay(id: draft.id, kind: "add", target: nil, draft: draft) {
                if let selected = try currency() { _ = try draft.minorUnits(in: selected) }
                try receive(id: draft.id, kind: "add", target: nil, draft: draft)
            }
        }
        return try database.transaction {
            if let selected = try currency(),
               try !database.rows("SELECT 1 FROM pending WHERE operation_id = ?", [.id(draft.id)],
                                  read: { try $0.integer(0) }).isEmpty {
                try save(draft, currency: selected)
            }
            return try readSnapshot()
        }
    }

    /// One confirmation covers the queue. Any invalid price rolls back both
    /// the choice and every payment, preserving the original pending drafts.
    func confirmCurrency(_ choice: LedgerCurrency, prices: [UUID: String] = [:],
                         overriding hint: LedgerCurrency? = nil) throws -> LedgerSnapshot {
        try database.transaction {
            let drafts = try pending()
            if let selected = try currency() {
                guard selected == choice else { throw LedgerError.conflict }
            } else {
                guard !drafts.isEmpty else { throw LedgerError.currency }
                if let requested = try messages().currencyHint(for: drafts),
                   requested != choice && hint != requested { throw LedgerError.currency }
                try register(choice)
                try database.insert("INSERT INTO default_currency(singleton, code) VALUES(1, ?)", [.text(choice.code)])
            }
            try database.execute("UPDATE chat_messages SET bound_code=? WHERE bound_code IS NULL", [.text(choice.code)])
            for draft in drafts {
                guard let newPrice = prices[draft.id], newPrice != draft.amount else {
                    try save(draft, currency: choice)
                    continue
                }
                // Keep the original receipt. The replacement, closure of the
                // old draft and the confirmed payment succeed or fail together.
                let revised = draft.correctingPrice(newPrice)
                try receive(id: revised.id, kind: "add", target: nil, draft: revised)
                try database.insert("INSERT INTO discarded VALUES (?, ?)", [.id(draft.id), .now])
                try database.execute("UPDATE chat_parts SET operation_id=? WHERE operation_id=?",
                                     [.id(revised.id), .id(draft.id)])
                try save(revised, currency: choice)
            }
            return try readSnapshot()
        }
    }

    /// Explicit preference changes apply only to future purchases. A pending
    /// manual receipt must finish or be discarded under the original default.
    func setDefaultCurrency(_ choice: LedgerCurrency) throws -> LedgerSnapshot {
        try database.transaction {
            guard try currency() != nil else { throw LedgerError.currency }
            guard try database.integer("SELECT EXISTS(SELECT 1 FROM unfinished_receipts)") == 0
            else { throw LedgerError.conflict }
            try register(choice)
            try database.execute("UPDATE default_currency SET code = ? WHERE singleton = 1", [.text(choice.code)])
            return try readSnapshot()
        }
    }

    private func register(_ choice: LedgerCurrency) throws {
        guard LedgerCurrency.lookup(choice.code) == choice else { throw LedgerError.currency }
        let code = SQLValue.text(choice.code)
        let scale = Int64(choice.scale)
        let known = try database.rows("SELECT scale FROM currency WHERE code = ?", [code]) { try $0.integer(0) }
        if let original = known.first {
            guard original == scale else { throw LedgerError.currency }
        } else {
            try database.insert("INSERT INTO currency(code, scale) VALUES(?, ?)", [code, .integer(scale)])
        }
    }

    func discardPending(id: UUID) throws -> LedgerSnapshot {
        try database.transaction {
            let discarded = try database.rows("SELECT 1 FROM discarded WHERE operation_id = ?", [.id(id)]) {
                try $0.integer(0)
            }
            if discarded.isEmpty {
                guard try database.rows("SELECT 1 FROM pending WHERE operation_id = ?", [.id(id)],
                                        read: { try $0.integer(0) }).count == 1
                else { throw LedgerError.conflict }
                try database.insert("INSERT INTO discarded VALUES (?, ?)", [.id(id), .now])
                try database.execute("UPDATE chat_parts SET discarded=1 WHERE operation_id=?", [.id(id)])
            }
            return try readSnapshot()
        }
    }

    func edit(_ draft: PurchaseDraft, replacing original: Purchase) throws -> LedgerSnapshot {
        guard draft.priorDraftID == nil else { throw LedgerError.conflict }
        return try change(original, id: draft.id, draft: draft)
    }

    func undo(_ original: Purchase, operationID: UUID) throws -> LedgerSnapshot {
        try change(original, id: operationID, draft: nil)
    }

    private func change(_ original: Purchase, id: UUID, draft: PurchaseDraft?) throws -> LedgerSnapshot {
        try database.transaction {
            try appendChange(original, id: id, draft: draft)
            return try readSnapshot()
        }
    }

    private func appendChange(_ original: Purchase, id: UUID, draft: PurchaseDraft?) throws {
        let kind = draft == nil ? "void" : "edit"
        if try isReplay(id: id, kind: kind, target: original.revision, draft: draft) { return }
        let current = try database.rows(Self.activePurchases + " WHERE p.seq = ?",
                                        [.integer(original.revision)], read: Self.purchase)
        guard current.first == original else { throw LedgerError.conflict }
        try receive(id: id, kind: kind, target: original.revision, draft: draft)
        if let draft {
            try save(draft, currency: original.currency, original: original)
        } else {
            try database.insert("""
                INSERT INTO revisions(operation_id, payment_id, replaces, recorded_ms, paid_day, code, scale)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, [.id(id), .id(original.id), .integer(original.revision), .now,
                      .text(original.paidDay), .text(original.currency.code), .integer(Int64(original.currency.scale))])
        }
    }

    /// Reverse only the exact rows displayed in the save confirmation. A stale
    /// price, edit, removal or completed card cancels the entire reversal.
    func undoSave(_ purchases: [Purchase], pending: [ChatPart] = []) throws -> LedgerSnapshot {
        guard !purchases.isEmpty || !pending.isEmpty,
              Set(purchases.map(\.id)).count == purchases.count,
              Set(pending.map(\.id)).count == pending.count else { throw LedgerError.conflict }
        return try database.transaction {
            for purchase in purchases {
                try appendChange(purchase, id: UUID(), draft: nil)
            }
            for (id, cards) in Dictionary(grouping: pending, by: \.messageID) {
                guard let message = try messages(id).first, message.state == .posted
                else { throw LedgerError.conflict }
                for card in cards {
                    guard card.needsPrice, message.parts.contains(card) else { throw LedgerError.conflict }
                    try database.execute("UPDATE chat_parts SET discarded=1 WHERE id=?", [.id(card.id)])
                }
            }
            return try readSnapshot()
        }
    }

    /// Append a restoration to this specific void. Keeping both revisions
    /// preserves historical spending checkpoints and the payment's identity.
    func restoreExpense(_ original: Purchase, removalID: UUID) throws -> LedgerSnapshot {
        try database.transaction {
            let removals = try database.rows("""
                SELECT seq FROM revisions r WHERE r.operation_id=? AND r.payment_id=?
                  AND r.replaces=? AND r.line_id IS NULL
                  AND NOT EXISTS (SELECT 1 FROM revisions n WHERE n.replaces=r.seq)
                """, [.id(removalID), .id(original.id), .integer(original.revision)]) { try $0.integer(0) }
            guard let target = removals.first,
                  let source = try readSource(for: original).first else { throw LedgerError.conflict }
            let draft = PurchaseDraft(id: UUID(), item: source.draft.item, amount: source.draft.amount,
                                      format: source.draft.format, paidDay: source.draft.paidDay,
                                      quantity: source.draft.quantity)
            try receive(id: draft.id, kind: "edit", target: target, draft: draft)
            let sequence = try database.insert("""
                INSERT INTO revisions(operation_id, payment_id, replaces, recorded_ms, paid_day,
                                      code, scale, total_minor, line_id)
                SELECT ?, payment_id, ?, ?, paid_day, code, scale, total_minor, line_id
                FROM revisions WHERE seq=?
                """, [.id(draft.id), .integer(target), .now, .integer(original.revision)])
            try database.insert("""
                INSERT INTO lines(revision, line_id, raw_label, item_key, amount_minor, quantity_decimal,
                                  unit, quoted_minor, price_basis)
                SELECT ?, line_id, raw_label, item_key, amount_minor, quantity_decimal,
                       unit, quoted_minor, price_basis FROM lines WHERE revision=?
                """, [.integer(sequence), .integer(original.revision)])
            return try readSnapshot()
        }
    }

    func save(_ draft: PurchaseDraft, currency: LedgerCurrency, original: Purchase? = nil) throws {
        let amount = try draft.minorUnits(in: currency)
        let lineID = original?.lineID ?? UUID()
        let sequence = try database.insert("""
            INSERT INTO revisions(operation_id, payment_id, replaces, recorded_ms, paid_day,
                                  code, scale, total_minor, line_id)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, [.id(draft.id), .id(original?.id ?? draft.id), original.map { .integer($0.revision) } ?? .null,
                  .now, .text(draft.paidDay), .text(currency.code), .integer(Int64(currency.scale)),
                  .integer(amount), .id(lineID)])
        let key = ItemName.key(draft.item)
        // The amount is the paid total. Store the exact decimal and unit in
        // the columns reserved by v1, never a rounded or extrapolated price.
        let measurement = draft.quantity.flatMap(LedgerQuantity.parse)
        try database.insert("""
            INSERT INTO lines(revision, line_id, raw_label, item_key, amount_minor, quantity_decimal, unit)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """, [.integer(sequence), .id(lineID), .text(draft.item), .text(key), .integer(amount),
                  measurement.map { .text($0.count) } ?? .null, measurement.map { .text($0.unit) } ?? .null])
    }

    private func isReplay(id: UUID, kind: String, target: Int64?, draft: PurchaseDraft?) throws -> Bool {
        let matches = try database.rows("""
            SELECT kind = ? AND target IS ? AND draft IS ? FROM receipts WHERE operation_id = ?
            """, [.text(kind), target.map(SQLValue.integer) ?? .null, try Self.payload(draft), .id(id)]) {
                try $0.integer(0)
            }
        guard let match = matches.first else { return false }
        guard match == 1 else { throw LedgerError.conflict }
        return true
    }

    func receive(id: UUID, kind: String, target: Int64?, draft: PurchaseDraft?) throws {
        try database.insert("""
            INSERT INTO receipts(operation_id, kind, target, draft, received_ms, time_zone, locale)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """, [.id(id), .text(kind), target.map(SQLValue.integer) ?? .null, try Self.payload(draft),
                  .now, .text(TimeZone.current.identifier), .text(Locale.current.identifier)])
    }

    private static func payload(_ draft: PurchaseDraft?) throws -> SQLValue {
        guard let draft else { return .null }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return .text(String(decoding: try encoder.encode(draft), as: UTF8.self))
    }

    func currency() throws -> LedgerCurrency? {
        try database.rows("SELECT code, scale FROM default_currency JOIN currency USING (code)") {
            LedgerCurrency(code: try $0.text(0), scale: Int(try $0.integer(1)))
        }.first
    }

    func pending() throws -> [PurchaseDraft] {
        try database.rows("SELECT operation_id, draft FROM pending ORDER BY arrival") { row in
            let bytes = Data(try row.text(1).utf8)
            guard let draft = try? JSONDecoder().decode(PurchaseDraft.self, from: bytes),
                  try row.id(0) == draft.id else { throw LedgerError.damaged }
            return draft
        }
    }

    // Keep the original view unchanged so opening an existing ledger requires
    // no migration. Repairing the first price does not reset the capture time.
    private static let activePurchases = """
        SELECT p.*, l.quantity_decimal, l.unit, coalesce(m.received_ms, prior.received_ms, origin.received_ms)
        FROM active_purchases p JOIN lines l ON l.revision = p.seq
        JOIN receipts origin ON origin.operation_id = p.payment_id
        LEFT JOIN receipts prior ON prior.operation_id = json_extract(origin.draft, '$.priorDraftID')
        LEFT JOIN chat_parts part ON part.operation_id = p.payment_id
        LEFT JOIN chat_messages m ON m.id = part.message_id
        """

    static func purchase(_ row: SQLRow) throws -> Purchase {
        let quantity: String?
        switch (try row.optionalText(8), try row.optionalText(9)) {
        case (nil, nil): quantity = nil
        case let (number?, unit?):
            let label = number + " " + unit
            guard LedgerQuantity.parse(label)?.label == label else { throw LedgerError.damaged }
            quantity = label
        default: throw LedgerError.damaged
        }
        return try Purchase(id: row.id(0), lineID: row.id(1), revision: row.integer(2), item: row.text(3),
                            amountMinor: row.integer(4), currency: LedgerCurrency(code: row.text(5), scale: Int(row.integer(6))),
                            paidDay: row.text(7), quantity: quantity)
    }

    func readSnapshot() throws -> LedgerSnapshot {
        var recordedMS: [UUID: Int64] = [:]
        let purchases = try database.rows(Self.activePurchases + " ORDER BY p.paid_day DESC, p.seq DESC") { row in
            let purchase = try Self.purchase(row)
            recordedMS[purchase.id] = try row.integer(10)
            return purchase
        }
        return try LedgerSnapshot(currency: currency(), purchases: purchases, pending: pending(),
                                  messages: messages(), knownNames: knownLabels(), editHistory: editHistory(),
                                  chats: chats(), activeChatID: selectedChat(), recordedMS: recordedMS)
    }
}

extension SQLValue {
    static func id(_ id: UUID) -> Self { .text(id.uuidString) }
    static var now: Self { .integer(Int64(Date().timeIntervalSince1970 * 1000)) }
}
#endif
