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
            if previous == nil, possibleLabel(input) != nil { return .review }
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
        if let prices = DaybookLanguage.priceQuestion(input, known: known) { return .query(prices) }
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
        SpendingQuery.lookup(input, known: known, firstWeekday: firstWeekday)
    }

    /// The journal has a single, explicit Save action for an exact parse.
    /// No predictions, previous questions or pending cards can supply values.
    static func journalRoute(_ input: ChatInput, known: Set<String>, firstWeekday: Int = Calendar.autoupdatingCurrent.firstWeekday) -> ChatIntent {
        let intent = route(input, known: known, previous: nil, firstWeekday: firstWeekday)
        switch intent {
        case .entries, .number, .query: return intent
        case .interpret:
            if let entries = ExpenseSuggestion.entries(for: input, journal: true) { return .entries(entries) }
        case .review:
            if let item = possibleLabel(input), known.contains(ItemName.key(item.item)),
               let amount = item.amount, QuestionDates.parse(amount, day: input.day) == nil {
                return .entries([item])
            }
            if !SpendingLanguage.isQuestion(input.text, following: false),
               let list = shorthand(input, journal: true),
               list.bareItems.allSatisfy({ commonItems.contains($0) || known.contains($0) }) {
                return .entries(list.entries)
            }
        }
        return intent
    }

    // "Can opener 12" looks like a question to the date/command grammar.
    // Only a complete, priced noun phrase can return to entry. An unfamiliar
    // label is editable first. A question mark or qualifier always wins.
    private static func possibleLabel(_ input: ChatInput) -> ChatEntry? {
        guard input.text.utf8.count <= VerifiedPurchase.maximumBytes,
              !input.text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        let words = input.text.split(whereSeparator: \.isWhitespace)
        guard (3...5).contains(words.count), let head = words.first, let amount = words.last,
              ["can", "sun", "show", "check"].contains(head.lowercased()),
              let end = words.dropLast().last,
              words.dropFirst().dropLast().allSatisfy({ isPurchaseWord($0) &&
                  !SpendingLanguage.isQuestion(String($0), following: false) }),
              (try? input.format.validate(String(amount))) != nil else { return nil }
        if let currency = input.currency, (try? input.format.minorUnits(String(amount), currency: currency)) == nil {
            return nil
        }
        let item = input.text[head.startIndex..<end.endIndex]
        let start = input.text[..<item.startIndex].utf8.count
        let price = input.text[..<amount.startIndex].utf8.count
        return ChatEntry(item: String(item), amount: String(amount), itemRange: start..<(start + item.utf8.count),
                         amountRange: price..<(price + amount.utf8.count))
    }

    /// Editable hints only. Never turn a partial match into payment evidence.
    /// A list must parse in full, even if only one price is missing.
    struct ReviewFields: Equatable {
        let item: String
        let amount: String?
        let quantity: String?
        var shop: String? = nil
        var variety: String? = nil
    }

    static func reviewFields(_ input: ChatInput) -> [ReviewFields] {
        if let item = possibleLabel(input) {
            return [ReviewFields(item: item.item, amount: item.amount, quantity: nil)]
        }
        guard input.text.utf8.count <= VerifiedPurchase.maximumBytes,
              !SpendingLanguage.isQuestion(input.text, following: false) else { return [] }
        if let list = shorthand(input, journal: true) {
            return list.entries.map { ReviewFields(item: $0.item, amount: $0.amount, quantity: $0.quantity,
                                                  shop: $0.shop, variety: $0.variety) }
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

    // A conflict must remain visible even when the text or amount cannot
    // be parsed. This evidence alone never authorizes posting a payment.
    static func explicitCurrency(_ input: ChatInput) -> LedgerCurrency? {
        let codes = currencies(in: input)
        guard codes.count == 1, let code = codes.first else { return nil }
        return input.currency?.code == code.code ? input.currency : code
    }

    static func hasMixedCurrencies(_ input: ChatInput) -> Bool {
        currencies(in: input).count > 1
    }

    // Some currency codes double as names, units or ordinary words. Require
    // uppercase for these so that "Bob 50" and "hair gel 5" keep their labels.
    private static let ordinaryCodes: Set<String> = [
        "all", "ang", "bam", "bob", "cop", "cup", "gel", "mad", "mop",
        "pen", "ron", "rub", "top", "try"
    ]

    static func currencyCode(_ token: Substring) -> LedgerCurrency? {
        guard let currency = LedgerCurrency.lookup(String(token)),
              token == currency.code || !ordinaryCodes.contains(token.lowercased()) else { return nil }
        return currency
    }

    private static func currencies(in input: ChatInput) -> Set<LedgerCurrency> {
        // Separating letters from numbers also catches "EUR5", "5eur" and
        // codes beside punctuation or a malformed price.
        let text = input.text
        let tokens = text.split { !$0.isLetter }
        // A hyphen or apostrophe inside a name is not an ISO boundary.
        // Keep codes adjacent to numbers and ordinary punctuation visible.
        let joiners: Set<Character> = ["-", "‐", "‑", "'", "’"]
        return Set(tokens.compactMap { word in
            guard let code = currencyCode(word) else { return nil }
            let before = text[..<word.startIndex], after = text[word.endIndex...]
            if let last = before.last, joiners.contains(last), before.dropLast().last?.isLetter == true { return nil }
            if let first = after.first, joiners.contains(first), after.dropFirst().first?.isLetter == true { return nil }
            return code
        })
    }

    /// A recognized, consistent code can inform the first picker. Only a
    /// fully parsed list can supply a currency for storage.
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
        var source = trimmed(input.text[...])
        if journal {
            if source.last == ".", source.dropLast().last?.isNumber == true { source.removeLast() }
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
            // Tolerate blank pasted lines and a comma followed by a newline.
            // An empty comma-separated field still makes the list ambiguous.
            if !source[index].isNewline || !trimmed(source[start..<index]).isEmpty {
                guard append(source[start..<index], to: &list, input: input, journal: journal) else { return nil }
            }
            start = source.index(after: index)
        }
        guard append(source[start...], to: &list, input: input, journal: journal) else { return nil }
        // An ISO suffix on the last row also applies to preceding rows.
        if input.currency == nil, let currency = list.currency {
            for amount in list.entries.compactMap(\.amount) {
                guard (try? input.format.minorUnits(amount, currency: currency)) != nil else { return nil }
            }
        }
        return list
    }

    private static func append(_ part: Substring, to list: inout ListInput, input: ChatInput, journal: Bool) -> Bool {
        // Each side must have an independent total. "Milk and bread for 5"
        // and "Milk 5 and bread" cannot assign that amount unambiguously.
        var start = part.startIndex
        if journal {
            for word in part.split(whereSeparator: \.isWhitespace) where word.lowercased() == "and" {
                guard appendItem(part[start..<word.startIndex], to: &list, input: input, journal: true),
                      list.entries.last?.amount != nil else { return false }
                start = word.endIndex
            }
        }
        guard appendItem(part[start...], to: &list, input: input, journal: journal) else { return false }
        return start == part.startIndex || list.entries.last?.amount != nil
    }

    private static func appendItem(_ part: Substring, to list: inout ListInput, input: ChatInput, journal: Bool) -> Bool {
        var text = trimmed(part)
        if journal, SpendingLanguage.isQuestion(String(text), following: false) { return false }
        // A shop follows a complete amount ("Milk 250 at Fresh Mart").
        // Do not treat a second number, time, rate or ISO code as a shop.
        // Slicing the original text preserves receipt evidence byte offsets.
        var shop: String?
        if journal, let marker = text.split(whereSeparator: \.isWhitespace).first(where: {
            $0 == "@" || $0.lowercased() == "at" || $0.lowercased() == "from"
        }) {
            let label = trimmed(text[marker.endIndex...])
            guard labelWords(label, isShop: true) else { return false }
            shop = String(label)
            text = trimmed(text[..<marker.startIndex])
        }
        var quantity: LedgerQuantity.Input?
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
                guard journal, let pieces = DaybookLanguage.takeCount(from: &words, format: input.format)
                else { return false }
                quantity = pieces
                counted = true
            }
            guard let first = words.first else { return false }
            text = text[first.startIndex...]
        }
        let boundary = text.firstIndex(where: { $0.isNumber || $0 == "?" }) ?? text.endIndex
        var item = trimmed(text[..<boundary])
        var price = text[boundary...]
        var code: LedgerCurrency?
        if boundary == text.endIndex {
            guard journal else { return false }
            list.bareItems.append(ItemName.key(String(text)))
        } else {
            // Consume a currency prefix before interpreting "for". Keep
            // original slices throughout so byte ranges still match the note.
            if journal, let token = item.split(whereSeparator: \.isWhitespace).last,
               let prefix = currencyCode(token) {
                code = prefix
                item = trimmed(item[..<token.startIndex])
            } else if text[..<boundary].last?.isWhitespace != true {
                return false
            } else if journal, let token = item.split(whereSeparator: \.isWhitespace).first,
                      let prefix = currencyCode(token) {
                code = prefix
                item = trimmed(item[token.endIndex...])
            }
        }
        if journal, let end = item.lastIndex(where: \.isWhitespace),
           item[item.index(after: end)...].lowercased() == "for" {
            guard price.first?.isNumber == true else { return false }
            item = trimmed(item[..<end])
        } else if counted {
            return false
        } else if journal, quantity == nil, price.first?.isNumber == true {
            // "Milk 2L 410" or "Oranges 6 for 170". A bare second
            // number without a unit or "for" is never a quantity.
            var words = price.split(whereSeparator: \.isWhitespace)[...]
            if let measure = DaybookLanguage.takeQuantity(from: &words, format: input.format, allowOf: false) {
                quantity = measure
            } else if words.dropFirst().first?.lowercased() == "for" {
                quantity = DaybookLanguage.takeCount(from: &words, format: input.format)
            }
            if let quantity, words.isEmpty, quantity.resolved(for: String(item)).unit == "kWh" {
                // "Electricity 433 units" gives consumption only. Keep it
                // pending for the actual charge, just like a missing price.
                list.bareItems.append(ItemName.key(String(item)))
                price = price[price.endIndex...]
            } else if quantity != nil {
                if words.first?.lowercased() == "for" { words.removeFirst() }
                if let token = words.first, let prefix = currencyCode(token) {
                    guard code == nil else { return false }
                    code = prefix
                    words.removeFirst()
                }
                guard let first = words.first, first.first?.isNumber == true else { return false }
                price = price[first.startIndex...]
            }
        }
        // Parentheses explicitly distinguish the variety from the item name.
        // Never strip free-form notes or numerical quantities from a receipt.
        var variety: String?
        if journal { variety = takeVariety(from: &item) }
        let words = item.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty, words.allSatisfy(isPurchaseWord),
              !item.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return false }

        if price.count > 3, let suffix = currencyCode(price.suffix(3)) {
            guard code == nil, journal || price.dropLast(3).last?.isWhitespace == true else { return false }
            code = suffix
            price = trimmed(price.dropLast(3))
        }
        if let code {
            // Retain the captured scale if the device's metadata changes.
            let currency = input.currency ?? code
            guard currency.code == code.code, (list.currency ?? currency) == currency,
                  price.first?.isNumber == true else { return false }
            list.currency = currency
        }
        let pending = price.isEmpty || price == "?"
        if shop != nil && pending && price != "?" { return false }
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
                                      quantity: quantity?.resolved(for: String(item)).label,
                                      shop: shop, variety: variety))
        return true
    }

    static func takeVariety(from item: inout Substring) -> String? {
        guard item.last == ")", let open = item.firstIndex(of: "(") else { return nil }
        let label = trimmed(item[item.index(after: open)..<item.index(before: item.endIndex)])
        guard labelWords(label, isShop: false) else { return nil }
        item = trimmed(item[..<open])
        return String(label)
    }

    // Keep status, time and rate language in the editable draft. These words
    // could qualify the entire purchase, even inside parentheses.
    private static let labelQualifiers: Set<String> = [
        "unpaid", "pending", "outstanding", "cancelled", "canceled", "unconfirmed", "postponed",
        "noon", "midnight", "morning", "evening", "night", "yday", "tonight", "previously",
        "only", "instead", "almost", "partially", "excluded", "plus", "extra", "tax", "tip",
        "cheaper", "expensive", "versus", "vs", "freebie", "discounted", "reimbursable"
    ]

    private static func labelWords(_ label: Substring, isShop: Bool) -> Bool {
        guard !label.isEmpty, label.count <= 80 else { return false }
        let words = label.split(whereSeparator: \.isWhitespace)
        guard words.count <= 6 else { return false }
        return words.allSatisfy { word in
            if isShop, word == "A" || word == "a" { return words.count > 1 }
            return word.split(omittingEmptySubsequences: false, whereSeparator: {
                $0 == "-" || $0 == "’" || $0 == "'"
            }).allSatisfy {
                isPurchaseWord($0) && !labelQualifiers.contains($0.lowercased())
                    && !SpendingLanguage.isQuestion(String($0), following: false)
            }
        }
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

    /// Apply the same safety checks to shorthand, explicit purchase
    /// sentences and model drafts. A known label cannot override them.
    static func isPurchaseWord(_ word: Substring) -> Bool {
        let key = word.lowercased()
        return isLabelWord(word) && currencyCode(word) == nil
            && !QuestionDates.namedDayOrMonth(key) && !uncertainPurchase.contains(key)
    }

    private static let uncertainPurchase: Set<String> = [
        "day", "days", "week", "weeks", "month", "months", "year", "years", "ago", "since", "up",
        "sent", "send", "gave", "got", "paidback", "borrow", "lend", "loan", "repayment", "iou",
        "debt", "advance", "reimburse", "savings", "saved", "save", "received", "gifted", "sold",
        "expected", "expect", "maybe", "probably", "approx", "approximately", "roughly", "costs",
        "qty", "quantity", "count", "x", "units", "pieces", "pcs", "plus", "minus",
        "rs", "rupees", "rupee", "pounds", "pound", "dollar", "dollars", "euros", "euro", "yen"
    ]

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
