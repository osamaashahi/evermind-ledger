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

    static func entries(for input: ChatInput) -> [ChatEntry]? {
        guard input.text.utf8.count <= VerifiedPurchase.maximumBytes,
              !input.text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }

        var sentence = input.text[...]
        while sentence.last?.isWhitespace == true { sentence.removeLast() }
        if sentence.last == "." { sentence.removeLast() }
        guard !sentence.isEmpty, !sentence.contains(where: \.isNewline) else { return nil }
        let words = sentence.split(whereSeparator: \.isWhitespace)
        let clauses = words.split(omittingEmptySubsequences: false) { $0.lowercased() == "and" }
        var continuation: Form?
        var entries: [ChatEntry] = []
        for clause in clauses {
            guard let (entry, form) = parse(clause, continuing: continuation, input: input)
            else { return nil }
            entries.append(entry)
            // A missing price cannot borrow a later amount. In "bought milk
            // and bread for 5" the 5 could be for both items.
            continuation = entry.amount == nil ? nil : form
        }
        return entries
    }

    private static func parse(_ clause: ArraySlice<Substring>, continuing previous: Form?,
                              input: ChatInput) -> (ChatEntry, Form)? {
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
        let price: ArraySlice<Substring>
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
        guard let item = span(label, in: input.text), label.allSatisfy(isLabelWord) else { return nil }
        let amount = span(price, in: input.text)
        if let amount {
            do {
                if let currency = input.currency {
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
                          itemRange: offsets(item), amountRange: amount.map(offsets)), form)
    }

    // Keep the captured bytes, including spaces within a label or grouped number.
    private static func span(_ words: ArraySlice<Substring>, in source: String) -> Substring? {
        guard let first = words.first, let last = words.last else { return nil }
        return source[first.startIndex..<last.endIndex]
    }

    private static func isLabelWord(_ word: Substring) -> Bool {
        let key = word.lowercased()
        return ConversationParser.isItemWord(word)
            && !VerifiedPurchase.ambiguous.contains(key) && !context.contains(key)
    }

    // Additional context in a noun phrase can change the payer, time, price
    // basis or intent. Leave those messages intact for explicit editing.
    private static let context: Set<String> = [
        "i", "we", "he", "she", "they", "his", "her", "our", "their", "your", "my",
        "us", "him", "someone", "everyone", "but", "if", "unless", "with", "without",
        "by", "to", "from", "at", "in", "before", "after", "last", "next", "tonight",
        "nearly", "almost", "instead", "split", "shared", "share", "back", "repaid",
        "couple", "several", "of", "zero", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty",
        "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand",
        "million", "billion"
    ]
}
