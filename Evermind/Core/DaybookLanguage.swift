import Foundation

enum DaybookLanguage {
    /// A measured quantity must have an explicit unit and be
    /// consumed in full. Leave the original slices intact for byte evidence.
    static func takeQuantity(from words: inout ArraySlice<Substring>, format: AmountFormat, allowOf: Bool = true) -> LedgerQuantity.Input? {
        guard let first = words.first, first.first?.isNumber == true else { return nil }
        let count = first.last?.isLetter == true ? 1 : 2
        guard words.count >= count,
              let quantity = LedgerQuantity.Input(words.prefix(count).joined(separator: " "),
                                                  decimalSeparator: format.decimalSeparator) else { return nil }
        words.removeFirst(count)
        if allowOf, words.first?.lowercased() == "of" { words.removeFirst() }
        return quantity
    }

    /// In a phrase with an explicit total, an integer can be a quantity.
    /// Never infer counts from prices, unit rates or decimal fragments.
    static func takeCount(from words: inout ArraySlice<Substring>, format: AmountFormat) -> LedgerQuantity.Input? {
        guard let count = words.first, count.allSatisfy(\.isNumber),
              let quantity = LedgerQuantity.Input(String(count), decimalSeparator: format.decimalSeparator, allowCount: true)
        else { return nil }
        words.removeFirst()
        return quantity
    }

    /// Only a single unqualified item can be compared to its previous rate.
    /// Leave time ranges and other qualifiers for the ordinary resolver.
    static func priceQuestion(_ input: ChatInput, known: Set<String> = []) -> SpendingQuery? {
        let text = input.text.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        let words = text.split(whereSeparator: \.isWhitespace)
        let keys = words.map { $0.lowercased() }
        let item: ArraySlice<Substring>
        let trend = keys.first == "is" || keys.first == "are"
        if trend, keys.suffix(3) == ["getting", "more", "expensive"] {
            item = words.dropFirst().dropLast(3)
        } else if trend, keys.suffix(2) == ["getting", "cheaper"] {
            item = words.dropFirst().dropLast(2)
        } else if keys.prefix(3) == ["unit", "price", "of"] || keys.prefix(3) == ["price", "history", "for"] {
            item = words.dropFirst(3)
        } else { return nil }
        guard !item.isEmpty else { return nil }
        var label = item.joined(separator: " ")
        if !item.allSatisfy(ConversationParser.isLabelWord) {
            guard let match = SpendingLanguage.storedName(label, known: known) else { return nil }
            label = match
        }
        return SpendingQuery(items: .named([label]), metric: .unitPrice)
    }

    /// A shelf price is a comparison input only. Never turn it into a
    /// purchase proposal. Preserve the amount in its captured number format.
    struct Offer {
        let item: String
        let amount: String
        let quantity: String
        let variety: String?
    }

    static func offer(_ input: ChatInput) -> Offer? {
        guard input.text.utf8.count <= VerifiedPurchase.maximumBytes,
              !input.text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !input.text.contains(where: \.isNewline) else { return nil }
        var body = input.text[...]
        while body.last?.isWhitespace == true { body.removeLast() }
        if body.last == "?" || body.last == "." { body.removeLast() }
        var words = body.split(whereSeparator: \.isWhitespace)[...]
        switch words.popFirst()?.lowercased() {
        case "is", "are":
            guard words.popLast()?.lowercased() == "cheaper" else { return nil }
        case "compare": break
        default: return nil
        }
        guard let quantity = takeQuantity(from: &words, format: input.format) ?? takeCount(from: &words, format: input.format),
              let boundary = words.firstIndex(where: { $0.lowercased() == "for" }) else { return nil }
        let label = words[..<boundary]
        guard let first = label.first, let last = label.last else { return nil }
        var name = input.text[first.startIndex..<last.endIndex]
        let variety = ConversationParser.takeVariety(from: &name)
        guard !name.isEmpty, name.split(whereSeparator: \.isWhitespace).allSatisfy(ConversationParser.isLabelWord) else { return nil }
        let item = String(name)
        var price = words[(boundary + 1)...]
        if let prefix = price.first, let code = ConversationParser.currencyCode(prefix) {
            guard input.currency?.code == code.code else { return nil }
            price.removeFirst()
        } else if let suffix = price.last, let code = ConversationParser.currencyCode(suffix) {
            guard input.currency?.code == code.code else { return nil }
            price.removeLast()
        }
        guard let start = price.first, let end = price.last else { return nil }
        let amount = String(input.text[start.startIndex..<end.endIndex])
        do {
            if let currency = input.currency {
                _ = try input.format.minorUnits(amount, currency: currency)
            } else {
                try input.format.validate(amount)
            }
        } catch { return nil }
        return Offer(item: item, amount: amount, quantity: quantity.resolved(for: item).label, variety: variety)
    }
}
