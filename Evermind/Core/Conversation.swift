import Foundation

/// Capture the original civil day and numerical conventions before inference.
struct ChatInput: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    // Missing in pre-v5 JSON. The original conversation keeps its identity
    // without changing a single byte of historical input.
    private let threadID: UUID?
    var chatID: UUID { threadID ?? LedgerChat.originalID }
    let text: String
    let day: String
    let format: AmountFormat
    let currency: LedgerCurrency?
    // An ISO hint belongs to the entire list. After deleting one item, the
    // original text must go, but remaining drafts still need their currency.
    private var redactedCurrencyCode: String?

    var currencyHint: LedgerCurrency? {
        if let code = redactedCurrencyCode { return LedgerCurrency.lookup(code) }
        return ConversationParser.suggestedCurrency(self)
    }

    func redacted(preserveCurrencyHint: Bool) -> ChatInput {
        var copy = ChatInput(id: id, text: "Original message removed", day: day,
                             format: format, currency: currency, chatID: chatID)
        if preserveCurrencyHint { copy.redactedCurrencyCode = currencyHint?.code }
        return copy
    }

    init(id: UUID = UUID(), text: String, day: String = PurchaseDay.key(Date()),
         format: AmountFormat = AmountFormat(), currency: LedgerCurrency? = nil,
         chatID: UUID = LedgerChat.originalID) {
        threadID = chatID == LedgerChat.originalID ? nil : chatID
        self.id = id
        self.text = text
        self.day = day
        self.format = format
        self.currency = currency
    }
}

struct ChatEntry: Codable, Equatable, Sendable {
    let item: String
    let amount: String?
    let itemRange: Range<Int>
    let amountRange: Range<Int>?
    var quantity: String? = nil
}

/// Manual review can leave an original price open while correcting a sibling.
enum ReviewedExpense: Sendable {
    case priced(PurchaseDraft)
    case unpriced(ChatEntry)
}

enum ChatIntent: Equatable, Sendable {
    case entries([ChatEntry])
    case query(SpendingQuery)
    case review, interpret, number
}

struct ChatPart: Equatable, Identifiable, Sendable {
    let id: UUID
    let messageID: UUID
    let item: String
    let evidence: ChatEntry?
    let operationID: UUID?
    let replyText: String?
    let discarded: Bool
    var quantity: String? = nil

    var needsPrice: Bool { operationID == nil && !discarded }
}

struct ChatMessage: Equatable, Identifiable, Sendable {
    enum State: String, Sendable {
        case received, processing, review, number, posted, question, discarded, linked
    }

    let input: ChatInput
    let currency: LedgerCurrency?
    let state: State
    let attempt: UUID?
    let query: SpendingQuery?
    var parts: [ChatPart] = []
    var suggestionAttempt: UUID?
    var prediction: V13Prediction?
    var receivedMS: Int64?
    var timeZone: String?

    var id: UUID { input.id }
    var unfinished: Bool { state == .received || state == .processing || state == .review }
}

struct PriceReply: Equatable, Sendable {
    let id: UUID
    let messageID: UUID
    let partID: UUID
    let amount: String
    let format: AmountFormat
    let numberMessage: UUID?

    init(id: UUID = UUID(), part: ChatPart, amount: String, format: AmountFormat = AmountFormat(),
         numberMessage: UUID? = nil) {
        self.id = id
        messageID = part.messageID
        partID = part.id
        self.amount = amount
        self.format = format
        self.numberMessage = numberMessage
    }
}

extension LedgerSnapshot {
    var waitingForPrice: [ChatPart] {
        messages.flatMap(\.parts).filter(\.needsPrice)
    }

    var pendingCount: Int {
        pending.count + waitingForPrice.count + messages.filter(\.unfinished).count
    }
}

extension Array where Element == ChatMessage {
    /// An explicitly typed ISO suffix outranks the device suggestion. A price
    /// correction drops the old price evidence, but keeps the message's hint.
    func currencyHint(for drafts: [PurchaseDraft]) -> LedgerCurrency? {
        let waiting = Set(drafts.map(\.id))
        for message in self where message.parts.contains(where: {
            $0.operationID.map(waiting.contains) == true
        }) {
            if let hint = message.input.currencyHint { return hint }
        }
        return nil
    }
}
