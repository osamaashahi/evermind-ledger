import Foundation

/// Parse the same captured text for the Send action and for the durable receipt.
/// Only a fully verified list can be returned as shorthand.
enum ConversationParser {
    static func parse(_ input: ChatInput, known: Set<String> = []) -> ChatIntent {
        let text = trimmed(input.text[...])
        guard !text.isEmpty, !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return .review }

        let key = ItemName.key(String(text))
        if text.first == "/" || key.hasPrefix("how much ") {
            return question(String(text), day: input.day)
        }
        if (try? input.format.validate(String(text))) != nil { return .number }
        if let list = shorthand(input), list.entries.allSatisfy({
            !$0.item.contains(where: \.isWhitespace) || known.contains(ItemName.key($0.item))
        }) {
            return .entries(list.entries)
        }

        // Free-form purchases still need independent verification. Unsupported
        // shorthand (including a malformed part) must never be retried as prose.
        let sentence = key.hasPrefix("i ") ? String(key.dropFirst(2)) : key
        if !text.contains("?"), ["paid ", "spent ", "bought ", "purchased "].contains(where: sentence.hasPrefix)
            || sentence.contains(" cost me ") {
            return .interpret
        }
        return .review
    }

    static func suggestedEntry(_ input: ChatInput) -> ChatEntry? {
        guard let list = shorthand(input), list.entries.count == 1,
              let entry = list.entries.first, entry.item.contains(where: \.isWhitespace)
        else { return nil }
        return entry
    }

    /// A suffix such as "220 EUR" can inform the first picker. The user's
    /// confirmation is still required, and a different saved code needs review.
    static func suggestedCurrency(_ input: ChatInput) -> LedgerCurrency? {
        shorthand(input)?.currency
    }

    private struct ListInput {
        var entries: [ChatEntry] = []
        var currency: LedgerCurrency?
    }

    private static func shorthand(_ input: ChatInput) -> ListInput? {
        var list = ListInput()
        let source = input.text
        var start = source.startIndex
        // Only a comma followed by the beginning of a label splits entries.
        // Every other comma stays in the amount for the captured number format.
        for comma in source.indices where source[comma] == "," {
            let tail = source[source.index(after: comma)...].drop(while: \.isWhitespace)
            guard tail.first?.isLetter == true else { continue }
            guard append(source[start..<comma], to: &list, input: input) else { return nil }
            start = tail.startIndex
        }
        guard append(source[start...], to: &list, input: input) else { return nil }
        return list
    }

    private static func append(_ part: Substring, to list: inout ListInput, input: ChatInput) -> Bool {
        let text = trimmed(part)
        guard let boundary = text.firstIndex(where: { $0.isNumber || $0 == "?" }),
              text[..<boundary].last?.isWhitespace == true else { return false }
        let item = trimmed(text[..<boundary])
        let words = item.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty, words.allSatisfy(isLabelWord),
              !item.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return false }

        var price = text[boundary...]
        if let space = price.lastIndex(where: \.isWhitespace) {
            let token = String(price[price.index(after: space)...])
            if token == token.uppercased(), let code = LedgerCurrency.lookup(token) {
                guard (input.currency ?? code) == code, (list.currency ?? code) == code else { return false }
                list.currency = code
                price = trimmed(price[..<space])
                guard price != "?" else { return false }
            }
        }
        let pending = price == "?"
        if !pending {
            do {
                if let currency = input.currency {
                    _ = try input.format.minorUnits(String(price), currency: currency)
                } else {
                    try input.format.validate(String(price))
                }
            } catch { return false }
        }
        func offsets(_ span: Substring) -> Range<Int> {
            let bytes = input.text.utf8
            let start = bytes.distance(from: bytes.startIndex, to: span.startIndex)
            return start..<(start + span.utf8.count)
        }
        list.entries.append(ChatEntry(item: String(item), amount: pending ? nil : String(price),
                                      itemRange: offsets(item), amountRange: pending ? nil : offsets(price)))
        return true
    }

    private static func trimmed(_ text: Substring) -> Substring {
        var body = text.drop(while: \.isWhitespace)
        while body.last?.isWhitespace == true { body = body.dropLast() }
        return body
    }

    static func isItemWord(_ word: Substring) -> Bool {
        guard isWord(word) else { return false }
        let text = String(word)
        // A code without a separate label and price is ambiguous. Keep names
        // that merely share a code's spelling (such as Bob) available.
        if text == text.uppercased(), LedgerCurrency.lookup(text) != nil { return false }
        return !reserved.contains(ItemName.key(text))
    }

    static func isLabelWord(_ word: Substring) -> Bool {
        let key = word.lowercased()
        return isItemWord(word)
            && !ambiguous.contains(key) && !context.contains(key)
    }

    // Additional context in a noun phrase can change the payer, time, price
    // basis or intent. Leave those messages intact for explicit editing.
    private static let context: Set<String> = [
        "i", "we", "he", "she", "they", "his", "her", "our", "their", "your", "my",
        "us", "him", "someone", "everyone", "but", "if", "unless", "with", "without",
        "by", "to", "from", "at", "in", "before", "after", "last", "next", "tonight",
        "nearly", "almost", "instead", "split", "shared", "share", "back",
        "couple", "several", "of", "zero", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty",
        "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand",
        "million", "billion"
    ]

    // A lone quantity, time, rate or pronoun cannot identify a purchase.
    static let ambiguous: Set<String> = [
        "a", "an", "the", "it", "this", "that", "them", "these", "those", "me", "you",
        "now", "both", "on", "too", "about", "around", "just", "another",
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "dozen", "half", "some", "more", "nothing"
    ]

    private static func isWord(_ word: Substring) -> Bool {
        guard word.first?.isLetter == true else { return false }
        return word.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .lowercaseLetter, .uppercaseLetter, .otherLetter, .titlecaseLetter, .modifierLetter,
                 .nonspacingMark, .spacingMark, .enclosingMark:
                return true
            default: return false
            }
        }
    }

    // These words can signal a different intent even in a previously confirmed
    // label. A person can still record an unusual name through explicit review.
    private static let reserved: Set<String> = [
        "budget", "budgeted", "limit", "plan", "planned", "planning", "might", "may", "will",
        "want", "need", "should", "would", "could", "tomorrow", "later", "due", "owe", "owed",
        "price", "priced", "cost", "rate", "per", "each", "total", "subtotal", "quote", "quoted",
        "quotes", "estimates", "bid", "bids", "offer", "offers", "offered", "asking", "advertised",
        "saw", "seen", "sale", "discount", "change", "refund", "refunded", "return", "returned",
        "income", "salary", "wages", "cashback", "reimbursement", "bonus", "received", "earned", "deposit", "transfer", "balance", "estimate", "estimated",
        "owes", "repay", "repaid", "borrowed", "lent", "reimbursed", "reversed", "reversal",
        "credited", "credit", "debit", "debited", "withdraw", "withdrawal", "withdrew", "transferred",
        "edit", "actually", "correction", "correct", "cancel", "cancelled", "canceled", "undo",
        "delete", "discard", "remove", "update", "no", "not", "never", "did", "is", "was",
        "what", "when", "which", "why", "how", "today", "yesterday", "for", "and", "or",
        "paid", "pay", "buy", "bought", "purchased", "purchase", "spend", "spent"
    ]

    private enum RelativeDay: String {
        case today, yesterday
    }

    private static func question(_ text: String, day: String) -> ChatIntent {
        var sentence = text[...]
        if sentence.last == "?" || sentence.last == "." { sentence.removeLast() }
        let words = sentence.split(whereSeparator: \.isWhitespace)
        if let command = words.first, command.first == "/" {
            if command.lowercased() == "/spent" {
                return named(words.dropFirst().joined(separator: " "), day: day)
            }
            guard words.count == 1, let period = RelativeDay(rawValue: command.dropFirst().lowercased())
            else { return .review }
            return spending(on: period, relativeTo: day)
        }

        let connector: String
        switch words.prefix(5).joined(separator: " ").lowercased() {
        case "how much did i pay": connector = "for"
        case "how much did i spend": connector = "on"
        default: return .review
        }

        // The date can precede the item list or follow it. Never turn a
        // missing item after "for" or "on" into a query for all purchases.
        var rest = words.dropFirst(5)
        var period: RelativeDay?
        if let first = rest.first, let date = RelativeDay(rawValue: first.lowercased()) {
            period = date
            rest.removeFirst()
        } else if let last = rest.last, let date = RelativeDay(rawValue: last.lowercased()) {
            period = date
            rest.removeLast()
        }
        if rest.isEmpty {
            guard let period else { return .review }
            return spending(on: period, relativeTo: day)
        }
        guard rest.first?.lowercased() == connector else { return .review }
        rest.removeFirst()
        if rest.last?.lowercased() == "together" { rest.removeLast() }
        guard !rest.contains(where: { RelativeDay(rawValue: $0.lowercased()) != nil }) else { return .review }
        let names = rest.joined(separator: " ").replacingOccurrences(of: " and ", with: ",", options: .caseInsensitive)
        return named(names, period: period, day: day)
    }

    private static func named(_ text: String, period: RelativeDay? = nil, day: String) -> ChatIntent {
        let names = text.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard names.allSatisfy({ name in
            let words = name.split(whereSeparator: \.isWhitespace)
            return !words.isEmpty && words.allSatisfy(isWord)
                && words.first?.lowercased() != "and" && words.last?.lowercased() != "and"
        }) else { return .review }
        return spending(on: period, relativeTo: day, items: .named(names))
    }

    private static func spending(on period: RelativeDay?, relativeTo day: String,
                                 items: SpendingQuery.Selection = .all) -> ChatIntent {
        var filter = SpendingFilter(today: day)
        filter.selection = items
        if let period {
            filter.period = .day
            if period == .yesterday {
                guard let previous = PurchaseDay.offset(day, by: -1) else { return .review }
                filter.day = previous
            }
        }
        guard let query = try? filter.query() else { return .review }
        return .query(query)
    }
}
