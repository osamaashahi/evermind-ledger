import Foundation

/// Everything the person is confirming. The receipt already persists the
/// exact sentence and its number format, so drafts need no second copy in SQL.
struct ExpenseProposal: Equatable, Sendable {
    let id: UUID
    let day: String
    let currency: LedgerCurrency?
    let format: AmountFormat
    let entries: [ChatEntry]
    var modelSuggested = false

    var pricedCount: Int { entries.compactMap(\.amount).count }

    func total(locale: Locale = .current) throws -> String? {
        try AmountFormat.total(entries.compactMap(\.amount).map { ($0, format) },
                               currency: currency, locale: locale)
    }

    func price(for entry: ChatEntry) -> String? {
        guard let amount = entry.amount else { return nil }
        guard let currency, let minor = try? format.minorUnits(amount, currency: currency)
        else { return amount }
        return currency.formatted(minor)
    }
}

extension ChatMessage {
    var proposal: ExpenseProposal? {
        guard state == .review else { return nil }
        if let entry = prediction?.verifiedEntry(for: input) {
            // A currency selected after capture may allow fewer decimal places.
            if let currency, let amount = entry.amount,
               (try? input.format.minorUnits(amount, currency: currency)) == nil { return nil }
            return ExpenseProposal(id: id, day: input.day, currency: currency, format: input.format,
                                   entries: [entry], modelSuggested: true)
        }
        let entries: [ChatEntry]
        switch ConversationParser.parse(input) {
        case .interpret:
            guard let suggested = ExpenseSuggestion.entries(for: input) else { return nil }
            entries = suggested
        case .review:
            guard let suggested = ConversationParser.suggestedEntry(input) else { return nil }
            entries = [suggested]
        case .entries, .query, .number:
            return nil
        }
        // A first currency choice can bind an earlier unconfirmed message.
        if let currency {
            if let hint = input.currencyHint, currency != hint { return nil }
            for amount in entries.compactMap(\.amount) {
                guard (try? input.format.minorUnits(amount, currency: currency)) != nil else { return nil }
            }
        }
        return ExpenseProposal(id: id, day: input.day, currency: currency, format: input.format, entries: entries)
    }
}
