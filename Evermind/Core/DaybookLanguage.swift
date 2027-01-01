import Foundation

enum DaybookLanguage {
    /// A measured quantity must have an explicit unit and be
    /// consumed in full. Leave the original slices intact for byte evidence.
    static func takeQuantity(from words: inout ArraySlice<Substring>, format: AmountFormat, allowOf: Bool = true) -> String? {
        guard let first = words.first, first.first?.isNumber == true else { return nil }
        let count = first.last?.isLetter == true ? 1 : 2
        guard words.count >= count,
              let quantity = LedgerQuantity.parse(words.prefix(count).joined(separator: " "),
                                                  decimalSeparator: format.decimalSeparator) else { return nil }
        words.removeFirst(count)
        if allowOf, words.first?.lowercased() == "of" { words.removeFirst() }
        return quantity.label
    }

    /// Only a single unqualified item can be compared to its previous rate.
    /// Leave time ranges and other qualifiers for the ordinary resolver.
    static func priceQuestion(_ input: ChatInput) -> SpendingQuery? {
        let text = input.text.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        let words = text.split(whereSeparator: \.isWhitespace)
        let keys = words.map { $0.lowercased() }
        let item: ArraySlice<Substring>
        if keys.first == "is", keys.suffix(3) == ["getting", "more", "expensive"] {
            item = words.dropFirst().dropLast(3)
        } else if keys.first == "is", keys.suffix(2) == ["getting", "cheaper"] {
            item = words.dropFirst().dropLast(2)
        } else if keys.prefix(3) == ["unit", "price", "of"] || keys.prefix(3) == ["price", "history", "for"] {
            item = words.dropFirst(3)
        } else { return nil }
        guard !item.isEmpty, item.allSatisfy(ConversationParser.isLabelWord) else { return nil }
        return SpendingQuery(items: .named([item.joined(separator: " ")]), metric: .unitPrice)
    }

    /// A shelf price is a comparison input only. Never turn it into a
    /// purchase proposal. Preserve the amount in its captured number format.
    static func offer(_ input: ChatInput) -> (item: String, amount: String, quantity: String)? {
        guard input.text.utf8.count <= VerifiedPurchase.maximumBytes,
              !input.text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !input.text.contains(where: \.isNewline) else { return nil }
        var body = input.text[...]
        while body.last?.isWhitespace == true { body.removeLast() }
        if body.last == "?" || body.last == "." { body.removeLast() }
        var words = body.split(whereSeparator: \.isWhitespace)[...]
        switch words.popFirst()?.lowercased() {
        case "is":
            guard words.popLast()?.lowercased() == "cheaper" else { return nil }
        case "compare": break
        default: return nil
        }
        guard let quantity = takeQuantity(from: &words, format: input.format),
              let boundary = words.firstIndex(where: { $0.lowercased() == "for" }) else { return nil }
        let label = words[..<boundary]
        guard let first = label.first, let last = label.last,
              label.allSatisfy(ConversationParser.isLabelWord) else { return nil }
        let item = String(input.text[first.startIndex..<last.endIndex])
        var price = words[(boundary + 1)...]
        if let suffix = price.last, let code = LedgerCurrency.lookup(String(suffix)) {
            // The suffix expresses an ISO code only. The captured currency
            // supplies the precision, even if the device's metadata changed.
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
        return (item, amount, quantity)
    }
}
