import Foundation

extension Purchase {
    /// Keep a real change back to the original price, but hide adjacent
    /// unchanged saves. The source sheet still contains every revision.
    func priorValues(in history: [Purchase]) -> [Purchase] {
        var next = self
        let distinct = history.reversed().filter { earlier in
            guard earlier.id == id, earlier.revision < next.revision else { return false }
            defer { next = earlier }
            return earlier.item != next.item || earlier.amountMinor != next.amountMinor ||
                earlier.paidDay != next.paidDay || earlier.currency != next.currency
        }
        return distinct.reversed()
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
            guard matches.count == 1, parts.filter({ $0.item == part.item }).count == 1 else { return nil }
            raw = matches.first?.amount
        }
        guard let raw,
              (try? input.format.minorUnits(raw, currency: firstSave.currency)) != firstSave.amountMinor
        else { return nil }
        return raw
    }
}
