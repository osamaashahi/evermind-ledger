import Foundation

/// Compare each field independently, so renaming a purchase does not hide
/// its last price correction. Unchanged saves remain visible in the source.
struct ExpenseEdits {
    let previousPrice: Purchase?
    let previousItem: String?
    let previousDay: String?
    let previousQuantity: String?

    init(_ current: Purchase, history: [Purchase]) {
        let earlier = history.lazy.filter { $0.id == current.id && $0.revision < current.revision }
        previousPrice = earlier.last { $0.amountMinor != current.amountMinor || $0.currency != current.currency }
        previousItem = earlier.last { $0.item != current.item }?.item
        previousDay = earlier.last { $0.paidDay != current.paidDay }?.paidDay
        previousQuantity = earlier.last { $0.quantity != current.quantity }?.quantity
    }
}

extension ChatMessage {
    /// A price changed during review was typed, never posted. Compare only
    /// an unambiguous original line. Never use this display hint for spending.
    func earlierInputPrice(for firstSave: Purchase) -> String? {
        guard let part = parts.first(where: { $0.operationID == firstSave.id }),
              part.item == firstSave.item else { return nil }
        let raw: String?
        if let entry = part.evidence {
            raw = entry.amount
        } else {
            // Manual edits intentionally have no payment evidence. Only name
            // a previous input if the parser can still match it exactly once.
            let entries = ExpenseSuggestion.entries(for: input) ??
                ConversationParser.suggestedEntry(input).map { [$0] } ?? []
            let matches = entries.filter { $0.item == part.item }
            guard matches.count <= 1, parts.filter({ $0.item == part.item }).count == 1 else { return nil }
            raw = matches.first?.amount ?? (parts.count == 1
                ? V13Prediction.typedPrice(in: input, for: part.item) : nil)
        }
        guard let raw,
              (try? input.format.minorUnits(raw, currency: firstSave.currency)) != firstSave.amountMinor
        else { return nil }
        return raw
    }
}
