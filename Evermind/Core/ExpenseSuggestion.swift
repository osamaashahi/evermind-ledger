import Foundation

/// A local, editable suggestion for a completed purchase. Match every clause
/// or leave the whole message for manual review. Suggestions never post money.
enum ExpenseSuggestion {
    private enum Form {
        case bought, paid, spent, costMe

        init?(verb: String) {
            switch verb {
            case "bought", "purchased": self = .bought
            case "paid": self = .paid
            case "spent": self = .spent
            default: return nil
            }
        }
    }

    // Only the journal supports an implicit piece count with an explicit
    // total. Do not reinterpret historical confirmation drafts as quantities.
    static func entries(for input: ChatInput, journal: Bool = false) -> [ChatEntry]? {
        guard input.text.utf8.count <= VerifiedPurchase.maximumBytes,
              !input.text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        if let measured = ConversationParser.measuredEntries(input) { return measured }

        var sentence = input.text[...]
        while sentence.last?.isWhitespace == true { sentence.removeLast() }
        if sentence.last == "." { sentence.removeLast() }
        guard !sentence.isEmpty, !sentence.contains(where: \.isNewline) else { return nil }
        let words = sentence.split(whereSeparator: \.isWhitespace)
        let clauses = words.split(omittingEmptySubsequences: false) { $0.lowercased() == "and" }
        var continuation: Form?
        var entries: [ChatEntry] = []
        for clause in clauses {
            guard let (entry, form) = parse(clause, continuing: continuation, input: input, journal: journal)
            else { return nil }
            entries.append(entry)
            // A missing price cannot borrow a later amount. In "bought milk
            // and bread for 5" the 5 could be for both items.
            continuation = entry.amount == nil ? nil : form
        }
        if ConversationParser.hasMixedCurrencies(input) { return nil }
        if input.currency == nil, let currency = ConversationParser.explicitCurrency(input) {
            for amount in entries.compactMap(\.amount) {
                guard (try? input.format.minorUnits(amount, currency: currency)) != nil else { return nil }
            }
        }
        return entries
    }

    private static func parse(_ clause: ArraySlice<Substring>, continuing previous: Form?,
                              input: ChatInput, journal: Bool) -> (ChatEntry, Form)? {
        var words = clause
        let personal = words.first?.lowercased() == "i"
        if personal { words.removeFirst() }
        guard let first = words.first?.lowercased() else { return nil }
        let verb = Form(verb: first)
        let form: Form
        if let verb {
            form = verb
            words.removeFirst()
        } else {
            guard !personal else { return nil }
            if words.contains(where: { $0.lowercased() == "cost" }) {
                form = .costMe
            } else if let previous {
                form = previous
            } else { return nil }
        }

        var label: ArraySlice<Substring>
        var price: ArraySlice<Substring>
        switch form {
        case .paid, .spent:
            let separator = form == .paid ? "for" : "on"
            guard let boundary = words.firstIndex(where: { $0.lowercased() == separator }) else { return nil }
            price = words[..<boundary]
            label = words[(boundary + 1)...]
        case .bought:
            if let boundary = words.firstIndex(where: { $0.lowercased() == "for" }) {
                label = words[..<boundary]
                price = words[(boundary + 1)...]
                guard !price.isEmpty else { return nil }
            } else {
                guard verb != nil else { return nil }
                if words.last?.lowercased() == "too" { words.removeLast() }
                label = words
                price = []
            }
        case .costMe:
            guard let boundary = words.firstIndex(where: { $0.lowercased() == "cost" }),
                  words[(boundary + 1)...].first?.lowercased() == "me" else { return nil }
            label = words[..<boundary]
            price = words[(boundary + 2)...]
        }

        if let article = label.first?.lowercased(), ["a", "an", "the", "my"].contains(article) {
            label.removeFirst()
        }
        var quantity = DaybookLanguage.takeQuantity(from: &label, format: input.format)
        if journal, quantity == nil, form == .bought, !price.isEmpty {
            quantity = DaybookLanguage.takeCount(from: &label, format: input.format)
        }
        guard let item = span(label, in: input.text), label.allSatisfy(ConversationParser.isPurchaseWord) else { return nil }
        // Keep the original numeric span. The message retains the ISO hint
        // for first-currency confirmation and conflict checks.
        var explicit: LedgerCurrency?
        if let first = price.first, let prefix = ConversationParser.currencyCode(first) {
            explicit = prefix
            price.removeFirst()
        } else if let last = price.last, let suffix = ConversationParser.currencyCode(last) {
            explicit = suffix
            price.removeLast()
        }
        if let explicit {
            guard !price.isEmpty, input.currency == nil || input.currency?.code == explicit.code else { return nil }
        }
        let amount = span(price, in: input.text)
        if let amount {
            do {
                if let currency = input.currency ?? explicit {
                    _ = try input.format.minorUnits(String(amount), currency: currency)
                } else {
                    try input.format.validate(String(amount))
                }
            } catch { return nil }
        } else if form != .bought { return nil }

        func offsets(_ span: Substring) -> Range<Int> {
            let start = input.text[..<span.startIndex].utf8.count
            return start..<(start + span.utf8.count)
        }
        return (ChatEntry(item: String(item), amount: amount.map(String.init),
                          itemRange: offsets(item), amountRange: amount.map(offsets),
                          quantity: quantity?.resolved(for: String(item)).label), form)
    }

    // Keep the captured bytes, including spaces within a label or grouped number.
    private static func span(_ words: ArraySlice<Substring>, in source: String) -> Substring? {
        guard let first = words.first, let last = words.last else { return nil }
        return source[first.startIndex..<last.endIndex]
    }
}
