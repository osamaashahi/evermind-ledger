import Foundation

/// Resolve a single category on either side of a live lookup. Never rewrite
/// the captured expense text, a historical citation or a unit-price request.
extension SpendingQuery {
    private static let categoryLabels: [String: ExpenseCategory] = {
        var aliases: [String: ExpenseCategory] = ["grocery": .groceries, "uncategorized": .other]
        for category in ExpenseCategory.allCases where category != .other {
            aliases[category.rawValue] = category
        }
        return aliases
    }()

    static func lookup(_ input: ChatInput, known: Set<String>, firstWeekday: Int) -> SpendingQuery {
        var text = input.text
        var itemNames = known
        var terms: Set<String> = []
        let words = Set(ItemName.key(text).split { !$0.isLetter }.map(String.init))
        // "Car" can be the name of a real expense. The explicit phrase
        // "car category" still allows the wider lookup in that journal.
        if words.contains("category") {
            for name in words where categoryLabels[name] != nil || name == "other" {
                let term = name == "other" ? "uncategorized" : name
                let pattern = #"(?i)\b"# + name + #"\s+category\b"#
                let updated = text.replacingOccurrences(of: pattern, with: term, options: .regularExpression)
                guard updated != text else { continue }
                itemNames.remove(term)
                terms.insert(term)
                text = updated
            }
        }
        terms.formUnion(words.intersection(categoryLabels.keys))
        let request = text == input.text ? input : ChatInput(text: text, day: input.day, format: input.format, currency: input.currency)
        guard case .query(let query) = ConversationParser.route(request, known: known.union(terms), previous: nil,
                                                               firstWeekday: firstWeekday) else { return .clarification }
        guard query.metric != .unitPrice else { return query }
        // A direct request for a specific purchase or a comparison between
        // two different products must retain its exact labels. A comparison
        // of periods for the same grocery can use the same set on both sides.
        let includeVariants = !words.contains("only") && !text.hasPrefix("/") &&
            ([.total, .list, .count, .exists].contains(query.metric)
             || (query.metric == .compare && query.against?.items == query.items))
        func resolve(_ selection: Selection) -> Selection? {
            guard case .named(let names) = selection else { return selection }
            if includeVariants, names.count == 1,
               let expanded = GroceryRecall.selection(for: names[0], known: itemNames) {
                return expanded
            }
            guard !terms.isEmpty else { return selection }
            let matches = names.compactMap { name -> ExpenseCategory? in
                let key = ItemName.key(name)
                return itemNames.contains(key) ? nil : categoryLabels[key]
            }
            if matches.isEmpty { return selection }
            guard names.count == 1, let category = matches.first else { return nil }
            return .category(category)
        }
        guard let selected = resolve(query.items) else { return .clarification }
        var other: Scope?
        if let comparison = query.against {
            guard let items = resolve(comparison.items) else { return .clarification }
            other = Scope(items: items, from: comparison.from, until: comparison.until)
        }
        return SpendingQuery(items: selected, from: query.from, until: query.until, metric: query.metric, against: other)
    }
}
