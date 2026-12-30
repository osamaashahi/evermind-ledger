import Foundation

/// A single captured message enters the interpreter. Only a proposal comes
/// back. The caller owns the active attempt, verification and database writes.
protocol ExpenseInterpreter: Sendable {
    func interpret(_ input: ChatInput) async throws -> [ChatEntry]
}

enum InterpretationError: LocalizedError {
    case unavailable, review

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "On-device interpretation is unavailable. Review the message to save an expense."
        case .review:
            return "Check the item and price before saving."
        }
    }
}

/// The model cannot authorize a posting. Independently account for every
/// clause and every operand, then require the proposal to agree byte for byte.
/// Step 1C deliberately supports a small set of explicit payment constructions.
enum VerifiedPurchase {
    static let maximumBytes = 1_024

    static func check(_ entries: [ChatEntry], for input: ChatInput) throws -> [ChatEntry] {
        let verified = try bind(entries.map { ($0.item, $0.amount) }, to: input)
        for (entry, source) in zip(entries, verified) {
            guard entry.itemRange == source.itemRange, entry.amountRange == source.amountRange
            else { throw InterpretationError.review }
        }
        return verified
    }

    static func bind(_ proposals: [(String, String?)], to input: ChatInput) throws -> [ChatEntry] {
        guard (1...2).contains(proposals.count), input.text.utf8.count <= maximumBytes,
              !input.text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw InterpretationError.review }

        var phrase = input.text[...]
        while phrase.last == " " { phrase.removeLast() }
        if phrase.last == "." { phrase.removeLast() }
        let words = phrase.split(separator: " ")
        let clauses = words.split(omittingEmptySubsequences: false) { $0.lowercased() == "and" }
        guard clauses.count == proposals.count else { throw InterpretationError.review }
        return try zip(clauses, proposals).map { clause, proposal in
            let source = try evidence(in: clause, input: input)
            guard proposal.0.utf8.elementsEqual(source.item.utf8),
                  proposal.1.map({ Array($0.utf8) }) == source.amount.map({ Array($0.utf8) })
            else { throw InterpretationError.review }
            return source
        }
    }

    private static func evidence(in words: ArraySlice<Substring>, input: ChatInput) throws -> ChatEntry {
        var parts = words
        if parts.first?.lowercased() == "i" { parts.removeFirst() }
        guard let verb = parts.popFirst()?.lowercased() else { throw InterpretationError.review }
        let item: Substring
        switch verb {
        case "paid", "spent":
            guard let label = parts.popLast(),
                  parts.popLast()?.lowercased() == (verb == "paid" ? "for" : "on"),
                  !parts.isEmpty else { throw InterpretationError.review }
            item = label
        case "bought":
            guard let label = parts.popFirst() else { throw InterpretationError.review }
            item = label
            if parts.count == 1, parts.first?.lowercased() == "too" {
                parts.removeFirst()
            } else if !parts.isEmpty {
                guard parts.popFirst()?.lowercased() == "for", !parts.isEmpty
                else { throw InterpretationError.review }
            }
        default:
            throw InterpretationError.review
        }

        guard ConversationParser.isItemWord(item), !ConversationParser.ambiguous.contains(item.lowercased())
        else { throw InterpretationError.review }
        func offsets(_ token: Substring) -> Range<Int> {
            let start = input.text[..<token.startIndex].utf8.count
            return start..<(start + token.utf8.count)
        }

        // Extract the complete price span, including any internal grouping
        // spaces. Never accept a prefix of a malformed number.
        if let first = parts.first, let last = parts.last {
            let token = input.text[first.startIndex..<last.endIndex]
            let amount = String(token)
            if let currency = input.currency {
                _ = try input.format.minorUnits(amount, currency: currency)
            } else {
                try input.format.validate(amount)
            }
            return ChatEntry(item: String(item), amount: amount,
                             itemRange: offsets(item), amountRange: offsets(token))
        }
        return ChatEntry(item: String(item), amount: nil, itemRange: offsets(item), amountRange: nil)
    }
}
