import Foundation

/// Resolve the destination only. A decision to open expense entry does not
/// authorize a write. Saving still requires the journal's original exact parse.
enum JournalIntent: Equatable, Sendable {
    case expense, question, ambiguous

    static func resolve(_ input: ChatInput, known: Set<String>) -> JournalIntent {
        let key = ItemName.key(input.text)
        if key.hasSuffix("?") && !key.hasSuffix(" ?") {
            // A pasted list ending in a nameless placeholder needs editing,
            // even though its final punctuation resembles a question.
            if let split = input.text.lastIndex(where: { $0 == "," || $0.isNewline }),
               input.text[input.text.index(after: split)...].allSatisfy({ $0.isWhitespace || $0 == "?" }) {
                let prefix = ChatInput(id: input.id, text: String(input.text[..<split]), day: input.day,
                                       format: input.format, currency: input.currency, chatID: input.chatID)
                if case .entries = ConversationParser.journalRoute(prefix, known: known) { return .expense }
            }
            return .question
        }
        if key.hasPrefix("search ") || key.hasPrefix("look up ") || DaybookLanguage.offer(input) != nil {
            return .question
        }
        switch ConversationParser.journalRoute(input, known: known) {
        case .entries, .number:
            // Includes a pending item ("Milk" or "Tea ?") and a price reply.
            return .expense
        case .query(let query):
            // A named item plus a single day can describe either an unpriced
            // purchase or a request for that day's total. A question mark,
            // explicit operation or longer period makes it a search.
            if (query.metric == .total || query.metric == .clarify),
               dayItem(input, known: known) != nil { return .ambiguous }
            return .question
        case .review, .interpret:
            // Preserve the ordinary correction path for malformed prices,
            // unsupported purchases and editable names such as "Can opener 12".
            if input.format.hasAmbiguousGrouping(in: input.text) { return .expense }
            if dayItem(input, known: known) != nil { return .ambiguous }
            return expansion(input, known: known, explicitSearch: false) == nil ? .expense : .question
        }
    }

    /// Search is always read-only. Keep native scopes (including categories)
    /// and expand only short forms that the full question grammar cannot read.
    static func lookup(_ input: ChatInput, known: Set<String>,
                       firstWeekday: Int = Calendar.autoupdatingCurrent.firstWeekday) -> SpendingQuery {
        let original = ConversationParser.lookup(input, known: known, firstWeekday: firstWeekday)
        guard original.metric == .clarify,
              let text = expansion(input, known: known, explicitSearch: true) else { return original }
        let request = ChatInput(id: input.id, text: text, day: input.day, format: input.format,
                                currency: input.currency, chatID: input.chatID)
        let result = ConversationParser.lookup(request, known: known, firstWeekday: firstWeekday)
        // A noun phrase that failed resolution must never broaden to all items.
        guard result.items != .all else { return .clarification }
        return result
    }

    /// For a manual form only. Never infer a date, amount or quantity from a
    /// search. Only an unambiguous single label is eligible for prefilling.
    static func expenseName(_ input: ChatInput, known: Set<String>) -> String {
        if let item = dayItem(input, known: known) { return item }
        if case .entries(let rows) = ConversationParser.journalRoute(input, known: known),
           rows.count == 1 { return rows[0].item }
        let hints = ConversationParser.reviewFields(input)
        if hints.count == 1 { return hints[0].item }
        guard let names = lookup(input, known: known).namedItems, names.count == 1 else { return "" }
        return names[0]
    }

    /// Relative days are anchored to the actual civil day, even while the
    /// journal is displaying a different date. Keep other drafts on their day.
    static func expenseDay(_ input: ChatInput, today: String) -> String {
        guard let phrase = dayPhrase(input) else { return input.day }
        return phrase.day == "today" ? today : (PurchaseDay.offset(today, by: -1) ?? input.day)
    }

    private static func dayItem(_ input: ChatInput, known: Set<String>) -> String? {
        guard let phrase = dayPhrase(input),
              !phrase.words.contains(where: {
                  $0.lowercased() == "category" || SpendingLanguage.isQuestion(String($0), following: false)
              }) else { return nil }
        return item(phrase.words, known: known)
    }

    private static func dayPhrase(_ input: ChatInput) -> (words: ArraySlice<Substring>, day: String)? {
        guard input.text.utf8.count <= 600, !input.text.contains("?"),
              !input.text.contains(where: \.isNewline) else { return nil }
        let words = input.text.split(whereSeparator: \.isWhitespace)
        guard let first = words.first, let last = words.last, words.count >= 2 else { return nil }
        let days = ["today", "yesterday"]
        guard words.filter({ days.contains($0.lowercased()) }).count == 1 else { return nil }
        if days.contains(last.lowercased()) { return (words.dropLast(), last.lowercased()) }
        if days.contains(first.lowercased()) { return (words.dropFirst(), first.lowercased()) }
        return nil
    }

    private static func item(_ words: ArraySlice<Substring>, known: Set<String>) -> String? {
        guard !words.isEmpty else { return nil }
        let name = words.joined(separator: " ")
        if let match = SpendingLanguage.storedName(name, known: known) { return match }
        guard words.count <= 5, words.allSatisfy({
            ConversationParser.isPurchaseWord($0) && !SpendingLanguage.isQuestion(String($0), following: false)
        }) else { return nil }
        return name
    }

    private static func expansion(_ input: ChatInput, known: Set<String>, explicitSearch: Bool) -> String? {
        guard input.text.utf8.count <= 600, !input.text.contains(where: \.isNewline) else { return nil }
        var body = input.text.trimmingCharacters(in: .whitespaces)
        if body.last == "?" { body.removeLast() }
        let words = body.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty, words.count <= 60 else { return nil }
        let keys = words.map { $0.lowercased() }
        for prefix in [["last", "price", "of"], ["last", "price", "for"], ["price", "of"], ["price", "for"]] {
            if keys.starts(with: prefix), let name = item(words.dropFirst(prefix.count), known: known) {
                return "How much did I pay for \(name) last time?"
            }
        }
        if keys.last == "price", let name = item(words.dropLast(keys.dropLast().last == "last" ? 2 : 1), known: known) {
            return "How much did I pay for \(name) last time?"
        }
        for prefix in [["search", "for"], ["search"], ["look", "up"]] where keys.starts(with: prefix) {
            let rest = words.dropFirst(prefix.count)
            guard !rest.isEmpty else { return nil }
            return "List purchases for \(rest.joined(separator: " "))?"
        }
        // Handle longer periods not already recognized as openers or suffixes.
        // A bare trailing number could be a price, even if it looks like a year.
        for index in keys.indices.dropFirst() where keys[index].first?.isNumber != true {
            guard QuestionDates.canStart(keys[index]) ||
                    ["in", "on", "over", "during", "for", "throughout"].contains(keys[index]) else { continue }
            let period = words[index...].joined(separator: " ")
            if QuestionDates.parse(period, day: input.day) != nil,
               let name = item(words[..<index], known: known) {
                return "How much did I spend on \(name) \(period)?"
            }
        }
        if explicitSearch, let name = item(words[...], known: known) {
            return "How much did I spend on \(name)?"
        }
        return nil
    }
}
