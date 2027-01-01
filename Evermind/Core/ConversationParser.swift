import Foundation

/// Parse the same captured text for the Send action and for the durable receipt.
/// Only a fully verified list can be returned as shorthand.
enum ConversationParser {
    /// Explicit questions that can't be resolved are still read-only turns.
    /// Keep this distinction out of the low-level validation API.
    static func route(_ input: ChatInput, known: Set<String>, previous: SpendingQuery?,
                      earlier: SpendingQuery? = nil, firstWeekday: Int = 2) -> ChatIntent {
        let result = parse(input, known: known, previous: previous, earlier: earlier, firstWeekday: firstWeekday)
        if case .review = result, SpendingLanguage.isQuestion(input.text, following: previous != nil) {
            return .query(.clarification)
        }
        return result
    }

    static func parse(_ input: ChatInput, known: Set<String> = [], previous: SpendingQuery? = nil,
                      earlier: SpendingQuery? = nil, firstWeekday: Int = 2) -> ChatIntent {
        let text = trimmed(input.text[...])
        guard !text.isEmpty, !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return .review }

        let key = ItemName.key(String(text))
        if text.first == "/" { return command(String(text), day: input.day) }
        if (try? input.format.validate(String(text))) != nil { return .number }
        if let prices = DaybookLanguage.priceQuestion(input) { return .query(prices) }
        let question = SpendingLanguage.isQuestion(String(text), following: previous != nil)
        // Confirmed multiword labels can begin with a weak imperative.
        // Never give a calendar fragment or interrogative write authority.
        if !question || SpendingLanguage.allowsLabel(key),
           let list = shorthand(input), let first = list.entries.first,
           (!question || known.contains(ItemName.key(first.item))) {
            // A measured purchase always needs an editable preview, even
            // when every label is known and the currency is already bound.
            if list.measured { return question ? .review : .interpret }
            if list.entries.allSatisfy({
                !$0.item.contains(where: \.isWhitespace) || known.contains(ItemName.key($0.item))
            }) {
                return .entries(list.entries)
            }
        }

        if question {
            guard let query = SpendingLanguage.resolve(String(text), day: input.day, previous: previous,
                                                       earlier: earlier, known: known, firstWeekday: firstWeekday)
            else { return .review }
            return .query(query)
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

    /// Ask never submits a purchase, even when the text looks like shorthand.
    static func lookup(_ input: ChatInput, known: Set<String>, firstWeekday: Int = Calendar.autoupdatingCurrent.firstWeekday) -> SpendingQuery {
        guard case .query(let query) = route(input, known: known, previous: nil, firstWeekday: firstWeekday) else { return .clarification }
        return query
    }

    /// The journal has a single, explicit Save action for an exact parse.
    /// No predictions, previous questions or pending cards can supply values.
    static func journalRoute(_ input: ChatInput, known: Set<String>, firstWeekday: Int = Calendar.autoupdatingCurrent.firstWeekday) -> ChatIntent {
        let intent = route(input, known: known, previous: nil, firstWeekday: firstWeekday)
        switch intent {
        case .entries, .number, .query: return intent
        case .interpret:
            if let entries = ExpenseSuggestion.entries(for: input) { return .entries(entries) }
        case .review:
            if !SpendingLanguage.isQuestion(input.text, following: false),
               let list = shorthand(input, journal: true),
               list.bareItems.allSatisfy({ commonItems.contains($0) || known.contains($0) }) {
                return .entries(list.entries)
            }
        }
        return intent
    }

    /// Editable hints only. Never turn a partial match into payment evidence.
    /// A list must parse in full, even if only one price is missing.
    struct ReviewFields: Equatable {
        let item: String
        let amount: String?
        let quantity: String?
    }

    static func reviewFields(_ input: ChatInput) -> [ReviewFields] {
        guard input.text.utf8.count <= VerifiedPurchase.maximumBytes,
              !SpendingLanguage.isQuestion(input.text, following: false) else { return [] }
        if let list = shorthand(input, journal: true) {
            return list.entries.map { ReviewFields(item: $0.item, amount: $0.amount, quantity: $0.quantity) }
        }
        let words = input.text.split(whereSeparator: \.isWhitespace)
        if words.count == 2, ["spent", "paid"].contains(words[0].lowercased()),
           (try? input.format.validate(String(words[1]))) != nil {
            return [ReviewFields(item: "", amount: String(words[1]), quantity: nil)]
        }
        return []
    }

    static func suggestedEntry(_ input: ChatInput) -> ChatEntry? {
        guard let list = shorthand(input), !list.measured, list.entries.count == 1,
              let entry = list.entries.first, entry.item.contains(where: \.isWhitespace)
        else { return nil }
        return entry
    }

    /// A suffix such as "220 EUR" can inform the first picker. The user's
    /// confirmation is still required, and a different saved code needs review.
    static func suggestedCurrency(_ input: ChatInput) -> LedgerCurrency? {
        // Hints must survive a relaunch even if the known names have changed.
        // Only journalRoute authorizes saving a list with bare item names.
        if let list = shorthand(input) { return list.currency }
        return shorthand(input, journal: true)?.currency
    }

    private struct ListInput {
        var entries: [ChatEntry] = []
        var bareItems: [String] = []
        var currency: LedgerCurrency?
        var measured: Bool { entries.contains { $0.quantity != nil } }
    }

    // A bare word could just as easily be a command, greeting or name.
    // Accept familiar purchases or confirmed labels. "Item ?" remains
    // available for an unfamiliar label without assigning it a price.
    private static let commonItems: Set<String> = [
        "milk", "bread", "egg", "eggs", "rice", "flour", "butter", "cheese", "yogurt", "oil",
        "sugar", "salt", "chicken", "meat", "fish", "fruit", "apples", "bananas", "vegetables",
        "onions", "potatoes", "tomatoes", "groceries", "water", "tea", "coffee", "juice", "snacks",
        "breakfast", "lunch", "dinner", "taxi", "bus", "train", "fuel", "petrol", "gas", "parking",
        "rent", "electricity", "internet", "laundry", "medicine", "soap", "shampoo", "toothpaste"
    ]

    static func measuredEntries(_ input: ChatInput) -> [ChatEntry]? {
        guard let list = shorthand(input), list.measured,
              !SpendingLanguage.isQuestion(input.text, following: false) else { return nil }
        return list.entries
    }

    private static func shorthand(_ input: ChatInput, journal: Bool = false) -> ListInput? {
        var list = ListInput()
        let source = trimmed(input.text[...])
        if journal {
            guard source.utf8.count <= VerifiedPurchase.maximumBytes,
                  !source.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\r"
                  }) else { return nil }
        }
        var start = source.startIndex
        // Before a quantity, require a space after the comma. Keep adjacent
        // digits together for prices like 1,500 and quantities like 1,5 L.
        for index in source.indices {
            if source[index] == "," {
                let remainder = source[source.index(after: index)...]
                let tail = remainder.drop(while: \.isWhitespace)
                guard tail.first?.isLetter == true ||
                        (remainder.first?.isWhitespace == true && tail.first?.isNumber == true) else { continue }
            } else if !journal || !source[index].isNewline {
                continue
            }
            guard append(source[start..<index], to: &list, input: input, journal: journal) else { return nil }
            start = source.index(after: index)
        }
        guard append(source[start...], to: &list, input: input, journal: journal) else { return nil }
        return list
    }

    private static func append(_ part: Substring, to list: inout ListInput, input: ChatInput, journal: Bool) -> Bool {
        var text = trimmed(part)
        if journal, SpendingLanguage.isQuestion(String(text), following: false) { return false }
        var quantity: String?
        var counted = false
        if text.first?.isNumber == true {
            guard input.text.utf8.count <= VerifiedPurchase.maximumBytes,
                  journal || !input.text.contains(where: \.isNewline) else { return false }
            var words = text.split(whereSeparator: \.isWhitespace)[...]
            if let measure = DaybookLanguage.takeQuantity(from: &words, format: input.format) {
                quantity = measure
            } else {
                // A bare count is unambiguous only with a separate total:
                // "6 oranges for 170". Never infer a unit price or multiply.
                guard journal, let count = words.first, count.allSatisfy(\.isNumber),
                      let pieces = LedgerQuantity.entered(String(count), decimalSeparator: input.format.decimalSeparator)
                else { return false }
                quantity = pieces.label
                counted = true
                words.removeFirst()
            }
            guard let first = words.first else { return false }
            text = text[first.startIndex...]
        }
        let boundary = text.firstIndex(where: { $0.isNumber || $0 == "?" }) ?? text.endIndex
        if boundary == text.endIndex {
            guard journal else { return false }
            list.bareItems.append(ItemName.key(String(text)))
        } else if text[..<boundary].last?.isWhitespace != true {
            return false
        }
        var item = trimmed(text[..<boundary])
        if quantity != nil, journal, let end = item.lastIndex(where: \.isWhitespace),
           item[item.index(after: end)...].lowercased() == "for" {
            guard boundary != text.endIndex, text[boundary].isNumber else { return false }
            item = trimmed(item[..<end])
        } else if counted {
            return false
        }
        let words = item.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty, words.allSatisfy(isLabelWord),
              !item.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return false }

        var price = text[boundary...]
        if let space = price.lastIndex(where: \.isWhitespace) {
            let token = String(price[price.index(after: space)...])
            if token == token.uppercased(), let code = LedgerCurrency.lookup(token) {
                // The suffix names the currency. Retain its captured scale
                // when the device now reports different decimal metadata.
                let currency = input.currency ?? code
                guard currency.code == code.code, (list.currency ?? currency) == currency else { return false }
                list.currency = currency
                price = trimmed(price[..<space])
                guard price != "?" else { return false }
            }
        }
        let pending = price.isEmpty || price == "?"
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
                                      itemRange: offsets(item), amountRange: pending ? nil : offsets(price),
                                      quantity: quantity))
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

    private static func command(_ text: String, day: String) -> ChatIntent {
        var body = text[...]
        if body.last == "?" || body.last == "." { body.removeLast() }
        let parts = body.split(whereSeparator: \.isWhitespace)
        guard let first = parts.first else { return .review }
        switch first.lowercased() {
        case "/spent":
            let names = parts.dropFirst().joined(separator: " ").components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard names.allSatisfy({ name in
                let words = name.split(whereSeparator: \.isWhitespace)
                return !words.isEmpty && words.allSatisfy(isWord)
                    && words.first?.lowercased() != "and" && words.last?.lowercased() != "and"
            }) else { return .review }
            return .query(SpendingQuery(items: .named(ItemName.unique(names))))
        case "/today", "/yesterday":
            guard parts.count == 1, let range = QuestionDates.parse(String(first.dropFirst()), day: day)
            else { return .review }
            return .query(SpendingQuery(items: .all, from: range.from, until: range.until))
        default: return .review
        }
    }
}
