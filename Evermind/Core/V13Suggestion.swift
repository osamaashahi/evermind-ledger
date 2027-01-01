import Foundation

/// Only text crosses into the frozen model. It has no handle to the store,
/// other messages, or saved preferences.
protocol SuggestionModel: Sendable {
    func predict(_ text: String) async throws -> V13Prediction
}

/// The research model counts Unicode scalars. ChatEntry uses UTF-8 byte
/// ranges into the immutable input. Never accept generated item or price text.
struct V13Prediction: Codable, Equatable, Sendable {
    struct Span: Codable, Equatable, Sendable {
        let start: Int
        let end: Int

        func slice(in text: String) -> Substring? {
            let scalars = text.unicodeScalars
            guard start >= 0, end > start, end <= scalars.count else { return nil }
            let a = scalars.index(scalars.startIndex, offsetBy: start)
            let b = scalars.index(scalars.startIndex, offsetBy: end)
            guard a.samePosition(in: text) != nil, b.samePosition(in: text) != nil else { return nil }
            return text[a..<b]
        }
    }

    let ready: Bool
    let event: Bool
    let readyScore: Double
    let intent: String
    let item: Span?
    let paid: Span?

    /// This is a fallback for a single, fully priced expense. An unsupported
    /// clause, a second operand or an explicit unit must remain in review.
    static func canSuggest(_ input: ChatInput) -> Bool {
        eligiblePrice(in: input) != nil
    }

    private static func eligiblePrice(in input: ChatInput) -> Substring? {
        guard input.text.utf8.count <= VerifiedPurchase.maximumBytes else { return nil }
        switch ConversationParser.parse(input) {
        case .entries, .number, .query: return nil
        case .review:
            guard ConversationParser.suggestedEntry(input) == nil,
                  !SpendingLanguage.isQuestion(input.text, following: false) else { return nil }
        case .interpret:
            guard ExpenseSuggestion.entries(for: input) == nil else { return nil }
        }
        let source = input.text
        guard !source.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !source.contains(where: \.isNewline),
              let first = source.firstIndex(where: \.isNumber),
              let last = source.lastIndex(where: \.isNumber) else { return nil }
        let amount = source[first...last]
        var after = source[amount.endIndex...]
        while after.last?.isWhitespace == true { after.removeLast() }
        if after.last == "." { after.removeLast() }
        let before = source[..<first]
        guard before.last?.isWhitespace != false, after.first?.isWhitespace != false else { return nil }
        do {
            if let currency = input.currency {
                _ = try input.format.minorUnits(String(amount), currency: currency)
            } else {
                try input.format.validate(String(amount))
            }
        } catch { return nil }

        // Keep the same ambiguity checks as shorthand. Allow grammatical
        // connectors around the item, never inside a proposed name.
        let words = before.split(whereSeparator: \.isWhitespace) + after.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty, words.count <= 40 else { return nil }
        for (index, word) in words.enumerated() {
            let key = word.lowercased()
            if paymentVerbs.contains(key) {
                let subject = words.prefix(index).map { $0.lowercased() }.filter { $0 != "just" }
                guard subject.isEmpty || subject == ["i"] else { return nil }
            } else if !connectors.contains(key) {
                guard ConversationParser.isPurchaseWord(word), !excluded.contains(key) else { return nil }
            }
        }
        return amount
    }

    private static let paymentVerbs: Set<String> = [
        "paid", "spent", "bought", "purchased", "got", "picked", "covered", "ordered"
    ]
    private static let connectors: Set<String> = [
        "i", "a", "an", "the", "my", "just", "for", "on", "at", "to", "from", "in", "of", "today", "up"
    ]
    private static let excluded: Set<String> = [
        "previous", "ago", "yesterday", "tomorrow", "monday", "tuesday", "wednesday",
        "thursday", "friday", "saturday", "sunday", "quoted", "roughly", "approximately",
        "plus", "minus", "including", "except", "also", "another", "instead", "abroad"
    ]

    /// The two predicted spans must describe the same payment. Reject a
    /// quantity or product number masquerading as a price, a venue substituted
    /// for the item, or an unexplained word omitted from a multiword name.
    private static func hasPaymentEvidence(in text: String, item: Substring, price: Substring) -> Bool {
        func words(_ slice: Substring) -> [String] {
            slice.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
        }
        func withoutArticle(_ tokens: [String]) -> [String] {
            guard let last = tokens.last, ["a", "an", "the", "my"].contains(last) else { return tokens }
            return Array(tokens.dropLast())
        }
        let itemFirst = item.endIndex <= price.startIndex
        let prefix = words(text[..<(itemFirst ? item.startIndex : price.startIndex)])
        var tail = text[(itemFirst ? price.endIndex : item.endIndex)...]
        while tail.last?.isWhitespace == true { tail.removeLast() }
        if tail.last == "." { tail.removeLast() }
        let rest = words(tail)
        if let first = rest.first, rest != ["today"] {
            // An unexplained trailing word could be part of the item or a
            // currency. A place can follow shorthand, never replace the item.
            let context = prefix.isEmpty ? ["at", "from"] : ["at", "from", "in", "on"]
            guard rest.count > 1, context.contains(first) else { return false }
        }
        if itemFirst {
            var lead = withoutArticle(prefix)
            if lead.last == "up", lead.dropLast().last == "picked" { lead.removeLast() }
            if let verb = lead.last, !paymentVerbs.contains(verb) { return false }
            let link = words(text[item.endIndex..<price.startIndex])
            guard !link.isEmpty else { return !lead.isEmpty || !rest.isEmpty }
            if link == ["for"] { return true }
            return link.count >= 3 && ["at", "from"].contains(link[0]) && link.last == "for"
        }
        // "Got 35 for ..." can be income. Never treat a number between
        // product words as an amount, even if it has decimal places.
        let link = withoutArticle(words(text[price.endIndex..<item.startIndex]))
        if prefix.isEmpty { return link == ["for"] }
        guard let verb = prefix.last, ["paid", "spent"].contains(verb) else { return false }
        return link == ["for"] || link == ["on"] || link == ["in"]
    }

    /// Review corrections intentionally have no payment evidence. To show
    /// the original typed amount, require one literal matching item and
    /// the same unambiguous price relationship used by the draft check.
    /// This never proposes an entry or runs inference again.
    static func typedPrice(in input: ChatInput, for item: String) -> String? {
        let text = input.text
        guard !item.isEmpty, let price = eligiblePrice(in: input),
              let match = text.range(of: item), text[match.upperBound...].range(of: item) == nil,
              match.upperBound <= price.startIndex || match.lowerBound >= price.endIndex,
              text[..<match.lowerBound].last?.isWhitespace != false,
              hasPaymentEvidence(in: text, item: text[match], price: price)
        else { return nil }
        return String(price)
    }

    func verifiedEntry(for input: ChatInput) -> ChatEntry? {
        // In addition to the hybrid's own ready cutoff, require its intent
        // head to agree. A score is not an estimate of financial accuracy.
        guard ready, event, intent == "purchase", (0.22...1).contains(readyScore),
              let price = Self.eligiblePrice(in: input),
              let literal = paid?.slice(in: input.text),
              literal.startIndex == price.startIndex, literal.endIndex == price.endIndex,
              let name = item?.slice(in: input.text),
              name.endIndex <= literal.startIndex || literal.endIndex <= name.startIndex,
              name.first?.isLetter == true, name.last?.isWhitespace == false,
              input.text[..<name.startIndex].last?.isWhitespace != false,
              name.split(whereSeparator: \.isWhitespace).allSatisfy(ConversationParser.isPurchaseWord),
              Self.hasPaymentEvidence(in: input.text, item: name, price: literal)
        else { return nil }
        let suffix = input.text[name.endIndex...]
        guard suffix.first?.isWhitespace != false ||
                suffix.trimmingCharacters(in: .whitespacesAndNewlines) == "." else { return nil }
        func offsets(_ token: Substring) -> Range<Int> {
            let start = input.text[..<token.startIndex].utf8.count
            return start..<(start + token.utf8.count)
        }
        return ChatEntry(item: String(name), amount: String(price),
                         itemRange: offsets(name), amountRange: offsets(price))
    }
}
