#if canImport(SQLite3)
import Foundation

extension LedgerStore {
    /// This transaction ends before parsing or starting an interpreter.
    /// A repeated send can resume the original input but cannot replace it.
    func capture(_ input: ChatInput) throws {
        try database.transaction { _ = try captureIfNew(input) }
    }

    /// Called inside the caller's transaction. Returns the existing message
    /// for an exact retry, or nil after a fresh capture.
    private func captureIfNew(_ input: ChatInput) throws -> ChatMessage? {
        guard !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              PurchaseDay.date(input.day, zone: .gmt) != nil else { throw LedgerError.conflict }
        if let prior = try messages(input.id).first {
            guard prior.input == input, prior.input.text.utf8.elementsEqual(input.text.utf8)
            else { throw LedgerError.conflict }
            return prior
        }
        guard try selectedChat() == input.chatID, try currency() == input.currency else { throw LedgerError.conflict }
        try database.insert("""
            INSERT INTO chat_messages(id,input,received_ms,time_zone,bound_code,state)
            VALUES (?,?,?,?,?,'received')
            """, [.id(input.id), try Self.json(input), .now, .text(TimeZone.current.identifier),
                  input.currency.map { .text($0.code) } ?? .null])
        return nil
    }

    /// An explicit manual save with no amount creates just one price card.
    /// Capture and card commit together, so an interruption cannot leave a
    /// manual item waiting to be interpreted as a new sentence.
    func addUnpriced(_ input: ChatInput, item: String, quantity: String?, shop: String? = nil,
                     variety: String? = nil) throws -> LedgerSnapshot {
        try PurchaseDraft.validateItem(item, quantity: quantity, shop: shop, variety: variety)
        guard let span = input.text.range(of: item, options: [.literal, .backwards]) else { throw LedgerError.conflict }
        let start = input.text[..<span.lowerBound].utf8.count
        let source = ChatEntry(item: item, amount: nil, itemRange: start..<(start + item.utf8.count),
                               amountRange: nil, quantity: quantity, shop: shop, variety: variety)
        return try database.transaction {
            if let prior = try captureIfNew(input) {
                guard prior.state == .posted, prior.parts.count == 1, prior.parts.first?.evidence == source
                else { throw LedgerError.conflict }
            } else {
                try addPart(UUID(), position: 0, item: item, draft: nil, evidence: source, to: message(input.id))
                try update(input.id, .posted)
            }
            return try readSnapshot()
        }
    }

    /// The entries on the Save button must be exactly the entries we commit.
    /// Capture and posting are atomic, including a mixed paid/pending list.
    func saveJournalEntries(_ input: ChatInput, entries: [ChatEntry],
                            quantities: [Int: String] = [:]) throws -> LedgerSnapshot {
        try database.transaction {
            // Manual responses may only fill a missing quantity. Validate
            // before capture and keep every original item, price and range.
            for (index, label) in quantities {
                guard entries.indices.contains(index), entries[index].quantity == nil,
                      LedgerQuantity.parse(label)?.label == label else { throw EntryError.invalidQuantity }
            }
            if let prior = try captureIfNew(input) {
                guard prior.state == .posted, prior.parts.map(\.evidence) == entries.map(Optional.some),
                      quantities.allSatisfy({ prior.parts[$0.key].quantity == $0.value })
                else { throw LedgerError.conflict }
                return try readSnapshot()
            }
            guard ConversationParser.journalRoute(input, known: try knownLabels()) == .entries(entries),
                  !entries.isEmpty else { throw LedgerError.conflict }
            guard !ConversationParser.hasMixedCurrencies(input) else { throw LedgerError.currency }
            if let hint = input.currencyHint,
               let expected = try input.currency ?? messages().currencyHint(for: pending()), hint != expected {
                throw LedgerError.conflict
            }
            _ = try AmountFormat.total(entries.compactMap(\.amount).map { ($0, input.format) },
                                       currency: input.currency)
            try post(entries, to: message(input.id), quantities: quantities)
            guard try message(input.id).state == .posted else { throw LedgerError.conflict }
            for entry in entries where entry.amount != nil { try rememberConfirmedName(entry.item) }
            return try readSnapshot()
        }
    }

    func send(_ input: ChatInput, evaluateInterpreter: Bool = false,
              suggest: Bool = false, standalone: Bool = false) throws -> LedgerSnapshot {
        try capture(input)
        return try database.transaction {
            try process(message(input.id), evaluateInterpreter: evaluateInterpreter, suggest: suggest, standalone: standalone)
            return try readSnapshot()
        }
    }

    /// A previous process cannot still own an active attempt on this connection.
    /// A captured input may have failed just before the user submitted a
    /// replacement. Display it for an explicit retry rather than silently posting.
    func recoverConversation() throws -> LedgerSnapshot {
        try database.transaction {
            try recoverAttempts()
            return try readSnapshot()
        }
    }

    func recoverAttempts() throws {
        try database.execute("UPDATE chat_messages SET state='review', attempt=NULL WHERE state='processing'", [])
        try database.execute("UPDATE chat_messages SET suggestion_attempt=NULL WHERE suggestion_attempt IS NOT NULL", [])
    }

    /// The two immediate predecessors in capture order, even on a delayed retry.
    /// A purchase, clarification or unrelated message breaks the chain.
    private func priorQuestions(before message: ChatMessage) throws -> (SpendingQuery?, SpendingQuery?) {
        let rows = try database.rows("""
            SELECT coalesce(query,'') FROM chat_messages WHERE chat_id=?
            AND rowid < (SELECT rowid FROM chat_messages WHERE id=?) ORDER BY rowid DESC LIMIT 2
            """, [.id(message.input.chatID), .id(message.id)]) { try $0.text(0) }
        let decoder = JSONDecoder()
        func decode(_ body: String?) throws -> SpendingQuery? {
            guard let body, !body.isEmpty else { return nil }
            return try decoder.decode(SpendingQuery.self, from: Data(body.utf8))
        }
        return try (decode(rows.first), decode(rows.dropFirst().first))
    }

    private func process(_ message: ChatMessage, evaluateInterpreter: Bool, suggest: Bool, standalone: Bool) throws {
        guard message.state == .received else { return }
        let (previous, earlier) = try standalone ? (nil, nil) : priorQuestions(before: message)
        switch ConversationParser.route(message.input, known: try knownLabels(),
                                        previous: previous, earlier: earlier) {
        case .entries(let entries):
            try post(entries, to: message)
        case .query(let query):
            try saveAnswer(to: message.id, query: query)
        case .number:
            try update(message.id, .number)
        case .interpret where evaluateInterpreter:
            try update(message.id, .processing, attempt: UUID())
        case .review, .interpret:
            try update(message.id, .review)
            if suggest, V13Prediction.canSuggest(message.input) {
                try database.execute("UPDATE chat_messages SET suggestion_attempt=? WHERE id=?",
                                     [.id(UUID()), .id(message.id)])
            }
        }
    }

    /// Unlike the historical interpreter experiment, completing a V13 job
    /// can only attach a suggestion. It cannot create a part or receipt.
    func finishSuggestion(_ id: UUID, attempt: UUID, prediction: V13Prediction?) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(id)
            guard original.state == .review, original.suggestionAttempt == attempt else { return try readSnapshot() }
            var value = SQLValue.null
            if !Task.isCancelled, let prediction, prediction.verifiedEntry(for: original.input) != nil {
                value = try Self.json(prediction)
            }
            try database.execute("UPDATE chat_messages SET suggestion_attempt=NULL,v13_prediction=? WHERE id=?",
                                 [value, .id(id)])
            return try readSnapshot()
        }
    }

    func retryInterpretation(_ id: UUID) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(id)
            guard original.state == .review || original.state == .processing,
                  case .interpret = ConversationParser.parse(original.input) else { throw LedgerError.conflict }
            try update(id, .processing, attempt: UUID())
            return try readSnapshot()
        }
    }

    /// A delayed completion is harmless after timeout, manual review, discard
    /// or another attempt. Check the persisted token inside the posting transaction.
    func finishInterpretation(_ id: UUID, attempt: UUID, entries: [ChatEntry]?) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(id)
            guard original.state == .processing, original.attempt == attempt else { return try readSnapshot() }
            if !Task.isCancelled, let entries, let verified = try? VerifiedPurchase.check(entries, for: original.input) {
                try post(verified, to: original)
            } else {
                try update(id, .review)
            }
            return try readSnapshot()
        }
    }

    private func post(_ entries: [ChatEntry], to message: ChatMessage, quantities: [Int: String] = [:]) throws {
        guard !entries.isEmpty else { throw LedgerError.conflict }
        do { try checkCurrency(of: message) }
        catch LedgerError.currency {
            try update(message.id, .review)
            return
        }
        // The first currency may have been selected while interpretation ran.
        if let currency = message.currency {
            for amount in entries.compactMap(\.amount) {
                guard (try? message.input.format.minorUnits(amount, currency: currency)) != nil else {
                    try update(message.id, .review)
                    return
                }
            }
        }
        for (position, entry) in entries.enumerated() {
            let id = UUID()
            let quantity = entry.quantity ?? quantities[position]
            let draft = entry.amount.map {
                PurchaseDraft(id: UUID(), item: entry.item, amount: $0,
                              format: message.input.format, paidDay: message.input.day, quantity: quantity,
                              shop: entry.shop, variety: entry.variety)
            }
            try addPart(id, position: position, item: entry.item, draft: draft, evidence: entry, to: message)
            if draft == nil, let chosen = quantities[position] {
                let details = PendingItemDetails(item: entry.item, quantity: chosen, paidDay: message.input.day,
                                                 shop: entry.shop, variety: entry.variety)
                try writePendingDetails(details, for: id)
            }
        }
        try update(message.id, .posted)
    }

    /// Rebuild the proposal inside the same transaction as the write. A late
    /// tap cannot revive a dismissal, accept a new currency or post twice.
    func confirmProposal(_ proposal: ExpenseProposal) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(proposal.id)
            guard let checked = original.proposal, checked == proposal else { throw LedgerError.conflict }
            _ = try checked.total()
            try checkCurrency(of: original)
            try post(checked.entries, to: original)
            for entry in checked.entries where entry.amount != nil {
                try rememberConfirmedName(entry.item)
            }
            return try readSnapshot()
        }
    }

    private func rememberConfirmedName(_ item: String) throws {
        let key = ItemName.key(item)
        if key.contains(" ") {
            try database.execute("INSERT OR IGNORE INTO confirmed_labels(item_key) VALUES(?)", [.text(key)])
        }
    }

    private func checkCurrency(of message: ChatMessage) throws {
        guard !ConversationParser.hasMixedCurrencies(message.input) else { throw LedgerError.currency }
        guard let hint = message.input.currencyHint else { return }
        let expected = try message.currency ?? messages().currencyHint(for: pending())
        if let expected, expected != hint { throw LedgerError.currency }
    }

    /// The editor can keep an existing missing price open, but cannot invent
    /// evidence or repeat a source line. A correction retains the raw message.
    func review(_ id: UUID, items: [ReviewedExpense]) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(id)
            guard original.state == .review || original.state == .processing, !items.isEmpty
            else { throw LedgerError.conflict }
            try checkCurrency(of: original)
            var available = original.proposal?.entries ?? []
            var prices: [(String, AmountFormat)] = []
            for (position, item) in items.enumerated() {
                switch item {
                case .manualPending(let details):
                    // A deliberate manual save has no parser/source byte ranges.
                    let partID = UUID()
                    try addPart(partID, position: position, item: details.item, draft: nil, evidence: nil, to: original)
                    try writePendingDetails(details, for: partID)
                case .unpriced(let entry):
                    guard entry.amount == nil, let index = available.firstIndex(of: entry)
                    else { throw LedgerError.conflict }
                    let source = available.remove(at: index)
                    try addPart(UUID(), position: position, item: source.item, draft: nil, evidence: source, to: original)
                case .priced(let draft):
                    guard draft.priorDraftID == nil else { throw LedgerError.conflict }
                    try draft.validate()
                    prices.append((draft.amount, draft.format))
                    try addPart(UUID(), position: position, item: draft.item, draft: draft, evidence: nil, to: original)
                    try rememberConfirmedName(draft.item)
                }
            }
            _ = try AmountFormat.total(prices, currency: original.currency)
            try update(id, .posted)
            return try readSnapshot()
        }
    }

    private func addPart(_ id: UUID, position: Int, item: String, draft: PurchaseDraft?,
                         evidence: ChatEntry?, to message: ChatMessage) throws {
        try PurchaseDraft.validateItem(item, quantity: draft?.quantity ?? evidence?.quantity,
                                       shop: draft?.shop ?? evidence?.shop, variety: draft?.variety ?? evidence?.variety)
        if let draft { try receive(id: draft.id, kind: "add", target: nil, draft: draft) }
        try database.insert("""
            INSERT INTO chat_parts(id,message_id,position,item,evidence,operation_id) VALUES(?,?,?,?,?,?)
            """, [.id(id), .id(message.id), .integer(Int64(position)), .text(item),
                  try evidence.map(Self.json) ?? .null, draft.map { .id($0.id) } ?? .null])
        if let draft, let currency = message.currency { try save(draft, currency: currency) }
    }

    private func writePendingDetails(_ details: PendingItemDetails, for partID: UUID) throws {
        try details.validate()
        try database.execute("""
            INSERT INTO pending_details(part_id,item,quantity,paid_day,shop,variety) VALUES(?,?,?,?,?,?)
            ON CONFLICT(part_id) DO UPDATE SET item=excluded.item,quantity=excluded.quantity,paid_day=excluded.paid_day,
                shop=excluded.shop,variety=excluded.variety
            """, [.id(partID), .text(details.item), details.quantity.map(SQLValue.text) ?? .null, .text(details.paidDay),
                  details.shop.map(SQLValue.text) ?? .null, details.variety.map(SQLValue.text) ?? .null])
    }

    func editPending(_ part: ChatPart, details: PendingItemDetails) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(part.messageID)
            guard original.state == .posted, part.needsPrice, original.parts.contains(part)
            else { throw LedgerError.conflict }
            try writePendingDetails(details, for: part.id)
            return try readSnapshot()
        }
    }

    func answer(_ reply: PriceReply) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(reply.messageID)
            guard original.state == .posted,
                  let part = original.parts.first(where: { $0.id == reply.partID }) else { throw LedgerError.conflict }
            let details = reply.details ?? PendingItemDetails(item: reply.part.item, quantity: reply.part.quantity,
                                                              paidDay: reply.part.paidDay ?? original.input.day,
                                                              shop: reply.part.shop, variety: reply.part.variety)
            let draft = PurchaseDraft(id: reply.id, item: details.item, amount: reply.amount,
                                      format: reply.format, paidDay: details.paidDay, quantity: details.quantity,
                                      shop: details.shop, variety: details.variety)
            if !part.needsPrice {
                let same = try database.rows("""
                    SELECT r.draft FROM chat_parts p JOIN receipts r ON r.operation_id=p.reply_id
                    WHERE p.id=? AND p.reply_id=? AND p.reply_text=? AND p.number_message IS ?
                    """, [.id(part.id), .id(reply.id), .text(reply.amount), reply.numberMessage.map(SQLValue.id) ?? .null]) {
                    try JSONDecoder().decode(PurchaseDraft.self, from: Data($0.text(0).utf8))
                }
                guard same.first == draft else { throw LedgerError.conflict }
                return try readSnapshot()
            }
            guard part == reply.part else { throw LedgerError.conflict }
            // A bound item keeps its original (possibly explicitly overridden)
            // currency. An unbound item cannot silently join a conflicting queue.
            if original.currency == nil { try checkCurrency(of: original) }
            if let numberID = reply.numberMessage {
                let number = try message(numberID)
                guard number.input.chatID == original.input.chatID, number.state == .number,
                      number.input.text == reply.amount, number.input.format == reply.format
                else { throw LedgerError.conflict }
                try update(numberID, .linked)
            }
            try draft.validate()
            try receive(id: draft.id, kind: "add", target: nil, draft: draft)
            try database.execute("DELETE FROM pending_details WHERE part_id=?", [.id(part.id)])
            try database.execute("""
                UPDATE chat_parts SET operation_id=?, reply_id=?, reply_text=?, number_message=?
                WHERE id=? AND message_id=? AND operation_id IS NULL AND discarded=0
                """, [.id(draft.id), .id(reply.id), .text(reply.amount), reply.numberMessage.map(SQLValue.id) ?? .null,
                      .id(part.id), .id(original.id)])
            if let currency = original.currency { try save(draft, currency: currency) }
            return try readSnapshot()
        }
    }

    func discardCard(_ part: ChatPart) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(part.messageID)
            guard let current = original.parts.first(where: { $0.id == part.id }),
                  current.needsPrice || current.discarded else { throw LedgerError.conflict }
            if !current.discarded {
                try database.execute("DELETE FROM pending_details WHERE part_id=?", [.id(part.id)])
                try database.execute("UPDATE chat_parts SET discarded=1 WHERE id=?", [.id(part.id)])
            }
            return try readSnapshot()
        }
    }

    func discardMessage(_ id: UUID) throws -> LedgerSnapshot {
        try database.transaction {
            let original = try message(id)
            guard original.unfinished || original.state == .number || original.state == .discarded
            else { throw LedgerError.conflict }
            try update(id, .discarded)
            return try readSnapshot()
        }
    }

    private func update(_ id: UUID, _ state: ChatMessage.State, attempt: UUID? = nil) throws {
        try database.execute("""
            UPDATE chat_messages SET state=?,attempt=?,suggestion_attempt=NULL,v13_prediction=NULL WHERE id=?
            """,
            [.text(state.rawValue), attempt.map(SQLValue.id) ?? .null, .id(id)])
    }

    static func json<T: Encodable>(_ value: T) throws -> SQLValue {
        .text(String(decoding: try JSONEncoder().encode(value), as: UTF8.self))
    }

    /// Current paid names include manual saves, renames and price replies.
    /// No additional history of manual entries is persisted for recognition.
    func knownLabels(active: [Purchase]? = nil) throws -> Set<String> {
        var labels = Set(try database.strings("SELECT item_key FROM confirmed_labels"))
        if let active {
            labels.formUnion(active.lazy.map { ItemName.key($0.item) })
        } else {
            labels.formUnion(try database.strings("""
                SELECT DISTINCT l.item_key FROM lines l
                WHERE NOT EXISTS (SELECT 1 FROM revisions r WHERE r.replaces = l.revision)
                """))
        }
        return labels
    }

    private func message(_ id: UUID) throws -> ChatMessage {
        guard let stored = try messages(id).first else { throw LedgerError.conflict }
        return stored
    }

    func messages(_ id: UUID? = nil) throws -> [ChatMessage] {
        let decoder = JSONDecoder()
        let key: [SQLValue] = [id.map(SQLValue.id) ?? .null]
        var parts: [UUID: [ChatPart]] = [:]
        _ = try database.rows("""
            SELECT p.id,p.message_id,coalesce(d.item,json_extract(r.draft,'$.item'),p.item),
                   p.evidence,coalesce(p.operation_id,''),coalesce(p.reply_text,''),p.discarded,
                   CASE WHEN d.part_id IS NULL THEN json_extract(r.draft,'$.quantity') ELSE d.quantity END,
                   d.paid_day,
                   CASE WHEN d.part_id IS NULL THEN json_extract(r.draft,'$.shop') ELSE d.shop END,
                   CASE WHEN d.part_id IS NULL THEN json_extract(r.draft,'$.variety') ELSE d.variety END
            FROM chat_parts p LEFT JOIN receipts r ON r.operation_id=p.operation_id
            LEFT JOIN pending_details d ON d.part_id=p.id
            WHERE ?1 IS NULL OR p.message_id=?1 ORDER BY p.message_id,p.position
            """, key) { row in
            let parent = try row.id(1)
            let evidence = try row.optionalText(3).map { try decoder.decode(ChatEntry.self, from: Data($0.utf8)) }
            let reply = try row.text(5)
            // A manual correction has no interpreted evidence. It still owns
            // an immutable add receipt, even after edits or a currency repair.
            let item = try row.text(2)
            let day = try row.optionalText(8)
            let operation = try row.text(4)
            // A correction can intentionally clear any of the original fields.
            let useEvidence = day == nil && operation.isEmpty
            let quantity = try useEvidence ? evidence?.quantity : row.optionalText(7)
            let shop = try useEvidence ? evidence?.shop : row.optionalText(9)
            let variety = try useEvidence ? evidence?.variety : row.optionalText(10)
            if let day {
                try PendingItemDetails(item: item, quantity: quantity, paidDay: day, shop: shop, variety: variety).validate()
            }
            let part = try ChatPart(id: row.id(0), messageID: parent, item: item,
                                    evidence: evidence,
                                    operationID: operation.isEmpty ? nil : row.id(4),
                                    replyText: reply.isEmpty ? nil : reply, discarded: row.integer(6) == 1,
                                    quantity: quantity, paidDay: day, shop: shop, variety: variety)
            parts[parent, default: []].append(part)
        }
        return try database.rows("""
            SELECT m.id,m.input,coalesce(m.bound_code,''),c.scale,m.state,coalesce(m.attempt,''),coalesce(m.query,''),
                   coalesce(m.suggestion_attempt,''),coalesce(m.v13_prediction,''),m.received_ms,m.time_zone
            FROM chat_messages m LEFT JOIN currency c ON c.code=m.bound_code
            WHERE ?1 IS NULL OR m.id=?1 ORDER BY m.rowid
            """, key) { row in
            let input = try decoder.decode(ChatInput.self, from: Data(row.text(1).utf8))
            let code = try row.text(2)
            let query = try row.text(6)
            let prediction = try row.text(8)
            guard let state = ChatMessage.State(rawValue: try row.text(4)), try input.id == row.id(0)
            else { throw LedgerError.damaged }
            return try ChatMessage(input: input,
                                   currency: code.isEmpty ? nil : LedgerCurrency(code: code, scale: Int(row.integer(3))),
                                   state: state, attempt: row.text(5).isEmpty ? nil : row.id(5),
                                   query: query.isEmpty ? nil : decoder.decode(SpendingQuery.self, from: Data(query.utf8)),
                                   parts: parts[input.id] ?? [],
                                   suggestionAttempt: row.text(7).isEmpty ? nil : row.id(7),
                                   prediction: prediction.isEmpty ? nil :
                                       try? decoder.decode(V13Prediction.self, from: Data(prediction.utf8)),
                                   receivedMS: row.integer(9), timeZone: row.text(10))
        }
    }
}
#endif
