import Foundation

struct LedgerSnapshot: Sendable, Equatable {
    let currency: LedgerCurrency?
    let purchases: [Purchase]
    let pending: [PurchaseDraft]
    var messages: [ChatMessage] = []
    var knownNames: Set<String> = []
    /// Superseded revisions in chronological order, keyed by stable payment ID.
    /// Only purchases in the current snapshot can contribute to spending.
    var editHistory: [UUID: [Purchase]] = [:]
    var chats: [LedgerChat] = []
    var activeChatID: UUID = LedgerChat.originalID
    /// Original capture time for each active payment, stable across later edits.
    var recordedMS: [UUID: Int64] = [:]
}

struct Purchase: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let lineID: UUID
    let revision: Int64
    let item: String
    let amountMinor: Int64
    let currency: LedgerCurrency
    let paidDay: String
    var quantity: String? = nil
    // Automatic labels also work for existing receipts. An explicit correction
    // belongs to this revision and travels with its original draft in backups.
    var categoryOverride: ExpenseCategory? = nil
    var shop: String? = nil
    var variety: String? = nil
    var category: ExpenseCategory { categoryOverride ?? .suggested(for: item) }
}

/// Each intent keeps its original ID across retries and its own number format.
struct PurchaseDraft: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let item: String
    let amount: String
    let format: AmountFormat
    let paidDay: String

    // First-choice price repairs keep a link to the immutable captured input.
    var priorDraftID: UUID? = nil
    // A missing measurement stays unknown, including in pre-quantity receipts.
    var quantity: String? = nil
    // Automatic labels also work for existing receipts. An explicit correction
    // belongs to this revision and travels with its original draft in backups.
    var categoryOverride: ExpenseCategory? = nil
    var shop: String? = nil
    var variety: String? = nil
    var category: ExpenseCategory { categoryOverride ?? .suggested(for: item) }

    func correctingPrice(_ price: String) -> PurchaseDraft {
        PurchaseDraft(id: UUID(), item: item, amount: price, format: format,
                      paidDay: paidDay, priorDraftID: id, quantity: quantity, categoryOverride: categoryOverride,
                      shop: shop, variety: variety)
    }

    static func trimmedLabel(_ text: String) -> String? {
        let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }

    static func validateLabels(shop: String?, variety: String?) throws {
        for case let value? in [shop, variety] {
            guard value == trimmedLabel(value), value.count <= 80,
                  !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.union(.newlines).contains)
            else { throw EntryError.invalidLabel }
        }
    }

    static func validateItem(_ item: String, quantity: String?, shop: String? = nil, variety: String? = nil) throws {
        guard !item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !item.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw EntryError.invalidItem }
        if let quantity, LedgerQuantity.parse(quantity)?.label != quantity {
            throw EntryError.invalidQuantity
        }
        try validateLabels(shop: shop, variety: variety)
    }

    func validate() throws {
        try Self.validateItem(item, quantity: quantity, shop: shop, variety: variety)
        guard PurchaseDay.date(paidDay, zone: .gmt) != nil else { throw EntryError.invalidDay }
        try format.validate(amount)
    }

    private func readStoredAmount(in currency: LedgerCurrency?) throws -> Int64 {
        try Self.validateItem(item, quantity: quantity, shop: shop, variety: variety)
        guard PurchaseDay.date(paidDay, zone: .gmt) != nil else { throw EntryError.invalidDay }
        return try format.storedUnits(amount, currency: currency)
    }

    func validateStoredDraft() throws {
        _ = try readStoredAmount(in: nil)
    }

    func historicalMinorUnits(in currency: LedgerCurrency) throws -> Int64 {
        try readStoredAmount(in: currency)
    }

    func minorUnits(in currency: LedgerCurrency) throws -> Int64 {
        try validate()
        return try format.minorUnits(amount, currency: currency)
    }
}

enum EntryError: LocalizedError {
    case invalidItem, invalidDay, invalidQuantity, invalidLabel

    var errorDescription: String? {
        switch self {
        case .invalidItem: return "Enter an item name on one line."
        case .invalidDay: return "Choose a valid purchase date."
        case .invalidLabel: return "Keep Shop/Brand and Variety on one line each, up to 80 characters."
        case .invalidQuantity: return "Enter a whole count like 6 or a measurement like \(LedgerQuantity.examples())."
        }
    }
}
